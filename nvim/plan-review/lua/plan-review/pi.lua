-- Sends messages to Pi through `message-socket.ts`, the Pi extension in the vault's
-- `Pi Extensions/` folder. Each interactive Pi session listens on
-- `$TMPDIR/pi-messages/<session ID>.sock` and describes itself in `<session ID>.json` beside the
-- socket. A client writes one line of JSON per connection, and the extension replies with one
-- line of JSON per status, `delivered` or `queued`, then `settled` when asked, or `error`.

local M = {}

--- Returns the folder holding the sockets. Pi finds it with Node's `os.tmpdir()`, which reads
--- `TMPDIR`, falls back to `/tmp`, and drops a trailing slash.
function M.folder()
	local tmp = vim.env.TMPDIR
	if tmp == nil or tmp == '' then
		tmp = '/tmp'
	end
	return tmp:gsub('/+$', '') .. '/pi-messages'
end

function M.socket(session_id)
	return M.folder() .. '/' .. session_id .. '.sock'
end

--- Returns the sessions that are listening, from the JSON files beside their sockets.
function M.sessions()
	local folder = M.folder()
	local sessions = {}
	if not vim.uv.fs_stat(folder) then
		return sessions
	end
	for name, kind in vim.fs.dir(folder) do
		if kind == 'file' and name:match '%.json$' then
			local ok, info = pcall(function()
				return vim.json.decode(table.concat(vim.fn.readfile(folder .. '/' .. name), '\n'))
			end)
			if ok and type(info) == 'table' and type(info.sessionId) == 'string' and vim.uv.fs_stat(M.socket(info.sessionId)) then
				sessions[#sessions + 1] = info
			end
		end
	end
	return sessions
end

--- Sends `request` to the session's socket. `on_reply` gets each reply as a table, and
--- `on_close` runs once the connection closes. Both run on the main loop. A failed connection
--- comes back as an `error` reply with `connect` set to true.
function M.send(session_id, request, on_reply, on_close)
	local pipe = vim.uv.new_pipe(false)
	local function close()
		if not pipe:is_closing() then
			pipe:close()
		end
	end

	pipe:connect(M.socket(session_id), function(connect_error)
		if connect_error then
			close()
			vim.schedule(function()
				on_reply {
					status = 'error',
					connect = true,
					message = ("Pi isn't listening for session %s (%s)."):format(session_id, connect_error),
				}
				on_close()
			end)
			return
		end

		local buffer = ''
		pipe:read_start(function(read_error, chunk)
			if read_error or not chunk then
				close()
				vim.schedule(on_close)
				return
			end
			buffer = buffer .. chunk
			local newline = buffer:find('\n', 1, true)
			while newline do
				local line = buffer:sub(1, newline - 1)
				buffer = buffer:sub(newline + 1)
				vim.schedule(function()
					local ok, reply = pcall(vim.json.decode, line)
					if ok and type(reply) == 'table' then
						on_reply(reply)
					else
						on_reply { status = 'error', message = "Pi sent a reply that isn't JSON." }
					end
				end)
				newline = buffer:find('\n', 1, true)
			end
		end)
		pipe:write(vim.json.encode(request) .. '\n')
	end)
end

return M
