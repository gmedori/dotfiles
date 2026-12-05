-- Reviews a Markdown plan an agent wrote, the way a pull request is reviewed. `:PlanReview`
-- turns on review mode for the current buffer, where the plan changes only through comments,
-- and `<C-s>` sends the review to the Pi session that wrote the plan. Pi revises the plan in
-- place, and the buffer reloads as the file changes on disk.
--
-- Keys in review mode:
-- - `c` comments on the line, or in visual mode on the selection.
-- - `<CR>` edits the comment under the cursor.
-- - `dd` deletes the comment under the cursor.
-- - `]r` and `[r` jump to the next and previous comments.
-- - `<C-s>` sends the review to Pi.

local comments = require 'plan-review.comments'
local editor = require 'plan-review.editor'
local pi = require 'plan-review.pi'

local M = {}

local namespace = vim.api.nvim_create_namespace 'plan-review'


--- The state of each buffer in review mode, keyed by buffer number. `waiting` is true from
--- sending a review until Pi settles, and `session_id` is the Pi session reviews go to.
local reviews = {}

local function notify(message, level)
	vim.notify(message, level or vim.log.levels.INFO, { title = 'plan-review' })
end

local function buffer_lines(buf)
	return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

local function refresh(buf)
	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	for _, comment in ipairs(comments.parse(buffer_lines(buf))) do
		vim.api.nvim_buf_set_extmark(buf, namespace, comment.start, 0, {
			end_row = comment.finish + 1,
			end_col = 0,
			hl_group = 'PlanReviewComment',
			hl_eol = true,
		})
	end
end

--- Runs `edit`, which changes the lines of `buf`, with the buffer briefly modifiable, then
--- saves the file so the disk always matches the buffer. The write skips autocommands so
--- formatters never rewrite the plan.
local function change(buf, edit)
	vim.bo[buf].modifiable = true
	local ok, message = pcall(edit)
	vim.bo[buf].modifiable = false
	if not ok then
		error(message)
	end
	vim.api.nvim_buf_call(buf, function()
		vim.cmd 'silent keepalt noautocmd write'
	end)
	refresh(buf)
end

--- Reloads `buf` if the file changed on disk and the watcher hasn't caught up yet. Every
--- action starts with it, so it works on the plan as it is now, and a save never prompts about
--- writing over a newer file.
local function sync(buf)
	vim.cmd('checktime ' .. buf)
end

--- Returns true, after telling the user why, when the review can't change right now.
local function busy(buf)
	if reviews[buf] and reviews[buf].waiting then
		notify('Pi is still revising the plan.', vim.log.levels.WARN)
		return true
	end
	return false
end

--- Returns the 0-based row holding `text` closest to `near`, or nil.
local function find_line(lines, text, near)
	local best
	for index, line in ipairs(lines) do
		if line == text and (best == nil or math.abs(index - 1 - near) < math.abs(best - near)) then
			best = index - 1
		end
	end
	return best
end

--- Returns the comment whose lines are `original`, closest to the 0-based row `near`, or nil.
local function find_comment(lines, original, near)
	local best
	for _, comment in ipairs(comments.parse(lines)) do
		local same = comment.finish - comment.start + 1 == #original
		for offset = 0, #original - 1 do
			same = same and lines[comment.start + offset + 1] == original[offset + 1]
		end
		if same and (best == nil or math.abs(comment.start - near) < math.abs(best.start - near)) then
			best = comment
		end
	end
	return best
end

--- Saves `body` for `target`, the comment a window is writing. A new target remembers the
--- line it was opened on, and becomes an existing one after its first save, so later saves
--- from the same window replace the comment. Returns an error message when it can't save.
local function save(buf, target, body)
	local invalid = comments.validate(body)
	if invalid then
		return invalid
	end
	if reviews[buf] == nil or not vim.api.nvim_buf_is_loaded(buf) then
		return 'The plan is no longer open in review mode.'
	end
	if reviews[buf].waiting then
		return 'Pi is still revising the plan. Save again once it finishes.'
	end

	sync(buf)
	local lines = buffer_lines(buf)
	if target.kind == 'new' then
		-- The plan can reload from disk while the window is open, so the line is found again by
		-- its text whenever the buffer has changed.
		local row = target.row
		if vim.b[buf].changedtick ~= target.changedtick then
			row = find_line(lines, target.text, target.row)
			if row == nil then
				return 'The line you commented on changed. Copy your comment, then add it again.'
			end
		end
		local insert_row, indent = comments.placement(buf, row)
		local formatted = comments.format(body, indent)
		change(buf, function()
			vim.api.nvim_buf_set_lines(buf, insert_row, insert_row, false, formatted)
		end)
		target.kind, target.start, target.lines = 'existing', insert_row, formatted
		return
	end

	local comment = find_comment(lines, target.lines, target.start)
	if comment == nil then
		return 'The comment changed or was deleted while you were editing it.'
	end
	local formatted = comments.format(body, comment.indent)
	change(buf, function()
		vim.api.nvim_buf_set_lines(buf, comment.start, comment.finish + 1, false, formatted)
	end)
	target.start, target.lines = comment.start, formatted
end

local function open_editor(buf, title, lines, insert, target)
	editor.open {
		title = title,
		name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ':t'),
		lines = lines,
		insert = insert,
		on_save = function(body)
			return save(buf, target, body)
		end,
	}
end

local function add(buf, row, quote)
	if busy(buf) then
		return
	end
	sync(buf)
	local target = {
		kind = 'new',
		row = row,
		text = buffer_lines(buf)[row + 1],
		changedtick = vim.b[buf].changedtick,
	}
	open_editor(buf, 'New comment', quote and { quote, '' } or { '' }, true, target)
end

local function add_on_selection(buf)
	local mode = vim.fn.mode()
	local first, last = vim.fn.getpos 'v', vim.fn.getpos '.'
	local text = vim.fn.getregion(first, last, { type = mode })
	vim.api.nvim_feedkeys(vim.keycode '<Esc>', 'nx', false)
	add(buf, math.max(first[2], last[2]) - 1, comments.quote(text))
end

local function edit(buf)
	if busy(buf) then
		return
	end
	sync(buf)
	local lines = buffer_lines(buf)
	local comment = comments.at(lines, vim.api.nvim_win_get_cursor(0)[1] - 1)
	if comment == nil then
		notify 'There is no comment under the cursor.'
		return
	end
	local target = {
		kind = 'existing',
		start = comment.start,
		lines = vim.list_slice(lines, comment.start + 1, comment.finish + 1),
	}
	open_editor(buf, 'Edit comment', comment.body, false, target)
end

local function delete(buf)
	if busy(buf) then
		return
	end
	sync(buf)
	local comment = comments.at(buffer_lines(buf), vim.api.nvim_win_get_cursor(0)[1] - 1)
	if comment == nil then
		notify 'There is no comment under the cursor.'
		return
	end
	change(buf, function()
		vim.api.nvim_buf_set_lines(buf, comment.start, comment.finish + 1, false, {})
	end)
end

local function jump(buf, forward)
	local row = vim.api.nvim_win_get_cursor(0)[1] - 1
	local found = comments.parse(buffer_lines(buf))
	local first, last, step = 1, #found, 1
	if not forward then
		first, last, step = #found, 1, -1
	end
	for index = first, last, step do
		local comment = found[index]
		if (forward and comment.start > row) or (not forward and comment.finish < row) then
			vim.cmd "normal! m'"
			vim.api.nvim_win_set_cursor(0, { comment.start + 1, 0 })
			return
		end
	end
	notify(forward and 'There are no more comments below.' or 'There are no more comments above.')
end

--- Calls `use` with the session to send to. The session comes from the buffer's last send,
--- then from `PI_SESSION_ID`, which Pi sets for the `nvim` it starts, then from the user.
local function choose_session(review, use)
	if review.session_id then
		use(review.session_id)
		return
	end
	if vim.env.PI_SESSION_ID and vim.env.PI_SESSION_ID ~= '' and not review.skip_environment then
		use(vim.env.PI_SESSION_ID)
		return
	end

	local sessions = pi.sessions()
	if #sessions == 0 then
		notify('No Pi session is listening. Run /reload in Pi to load message-socket.ts.', vim.log.levels.ERROR)
	elseif #sessions == 1 then
		use(sessions[1].sessionId)
	else
		vim.ui.select(sessions, {
			prompt = 'Send the review to which Pi session?',
			format_item = function(session)
				local name = session.sessionName or vim.fn.fnamemodify(session.cwd, ':~')
				return ('%s (%s)'):format(name, vim.fn.fnamemodify(session.cwd, ':~'))
			end,
		}, function(session)
			if session then
				use(session.sessionId)
			end
		end)
	end
end

local function send(buf)
	local review = reviews[buf]
	if busy(buf) then
		return
	end
	sync(buf)
	if #comments.parse(buffer_lines(buf)) == 0 then
		notify 'There are no comments to send.'
		return
	end

	-- The plan-review skill explains the comment format and how to revise the plan, so the
	-- message only points to it.
	local text = ('I left review comments in %s. Use the plan-review skill to revise the plan.'):format(
		vim.api.nvim_buf_get_name(buf)
	)

	choose_session(review, function(session_id)
		review.waiting = true
		local finished = false
		pi.send(session_id, { text = text, deliverAs = 'followUp', waitForSettle = true }, function(reply)
			if reply.status == 'delivered' or reply.status == 'queued' then
				review.session_id = session_id
				notify(reply.status == 'queued' and 'Pi is busy, so it will read the review next.' or 'Sent the review to Pi.')
			elseif reply.status == 'settled' then
				finished, review.waiting = true, false
				if reply.aborted then
					notify('Pi stopped before it finished revising the plan.', vim.log.levels.WARN)
				else
					notify 'Pi finished revising the plan.'
				end
			elseif reply.status == 'error' then
				finished, review.waiting = true, false
				if reply.connect then
					-- A stale session ID shouldn't block the next send, so the next one asks.
					review.session_id, review.skip_environment = nil, true
					notify(reply.message .. ' Press <C-s> again to pick a session.', vim.log.levels.ERROR)
				else
					notify('Pi: ' .. tostring(reply.message), vim.log.levels.ERROR)
				end
			end
		end, function()
			if not finished then
				review.waiting = false
				notify('The connection to Pi closed before Pi finished.', vim.log.levels.WARN)
			end
		end)
	end)
end

local function stop(buf)
	local review = reviews[buf]
	if review == nil then
		return
	end
	reviews[buf] = nil
	for _, handle in ipairs { review.watcher, review.timer } do
		if not handle:is_closing() then
			handle:close()
		end
	end
end

--- Watches the plan's folder and checks the buffer against the file when anything in it
--- changes. Agents often save by writing a new file and renaming it over the old one, which
--- would end a watch on the file itself.
local function watch(buf, path)
	local watcher = assert(vim.uv.new_fs_event())
	local timer = assert(vim.uv.new_timer())
	watcher:start(vim.fs.dirname(path), {}, function(watch_error)
		if watch_error then
			return
		end
		timer:stop()
		timer:start(
			50,
			0,
			vim.schedule_wrap(function()
				if vim.api.nvim_buf_is_loaded(buf) then
					vim.cmd('checktime ' .. buf)
				end
			end)
		)
	end)
	return watcher, timer
end

--- Wraps long lines at word boundaries for the plan in the current window, as `:setlocal` does,
--- since plans are prose. Other buffers in the window keep their own setting.
local function wrap_lines()
	vim.wo[0][0].wrap = true
	vim.wo[0][0].linebreak = true
end

--- Turns on review mode for `buf`.
function M.start(buf)
	buf = buf or vim.api.nvim_get_current_buf()
	local path = vim.api.nvim_buf_get_name(buf)
	if reviews[buf] then
		notify 'This buffer is already in review mode.'
		return
	end
	if vim.bo[buf].buftype ~= '' or path == '' or not vim.uv.fs_stat(path) then
		notify('Review mode needs a buffer with a saved file.', vim.log.levels.ERROR)
		return
	end
	if vim.bo[buf].modified then
		notify('Save your changes before starting the review.', vim.log.levels.ERROR)
		return
	end

	vim.bo[buf].modifiable = false
	vim.bo[buf].autoread = true
	wrap_lines()
	local watcher, timer = watch(buf, path)
	reviews[buf] = { watcher = watcher, timer = timer, waiting = false }

	local function map(modes, lhs, action, description)
		vim.keymap.set(modes, lhs, function()
			action(buf)
		end, { buffer = buf, nowait = true, desc = description })
	end
	map('n', 'c', function()
		add(buf, vim.api.nvim_win_get_cursor(0)[1] - 1)
	end, 'Comment on the line')
	map('x', 'c', add_on_selection, 'Comment on the selection')
	map('n', '<CR>', edit, 'Edit the comment under the cursor')
	map('n', 'dd', delete, 'Delete the comment under the cursor')
	map('n', ']r', function()
		jump(buf, true)
	end, 'Next review comment')
	map('n', '[r', function()
		jump(buf, false)
	end, 'Previous review comment')
	map('n', '<C-s>', send, 'Send the review to Pi')

	local group = vim.api.nvim_create_augroup('plan-review-' .. buf, { clear = true })
	vim.api.nvim_create_autocmd({ 'BufReadPost', 'FileChangedShellPost' }, {
		group = group,
		buffer = buf,
		callback = function()
			refresh(buf)
		end,
	})
	vim.api.nvim_create_autocmd('BufWinEnter', {
		group = group,
		buffer = buf,
		callback = wrap_lines,
	})
	vim.api.nvim_create_autocmd({ 'BufUnload', 'BufWipeout' }, {
		group = group,
		buffer = buf,
		callback = function()
			stop(buf)
		end,
	})
	refresh(buf)
end

--- Returns the review state of `buf`, for tests.
function M.state(buf)
	return reviews[buf]
end

function M.setup()
	local function highlight()
		vim.api.nvim_set_hl(0, 'PlanReviewComment', { link = 'DiagnosticVirtualTextInfo', default = true })
	end
	highlight()
	vim.api.nvim_create_autocmd('ColorScheme', {
		group = vim.api.nvim_create_augroup('plan-review-highlight', { clear = true }),
		callback = highlight,
	})
	vim.api.nvim_create_user_command('PlanReview', function()
		M.start()
	end, { desc = 'Review the Markdown plan in this buffer with comments, and send them to Pi' })
end

return M
