-- The floating window where a comment is written. Its buffer has `buftype=acwrite`, so `:w`
-- and `:wq` hand the text to the caller instead of writing a file, and `:q` with unsaved
-- changes refuses with E37 until `:q!`, as in any other buffer.

local M = {}

--- Counts the windows opened, so each comment buffer gets a unique name.
local opened = 0

--- Opens a comment window and returns its buffer.
---
--- `options` has these fields:
--- - `title`, the window's title.
--- - `name`, a name for the plan, used in the buffer's name.
--- - `lines`, the text to start with.
--- - `insert`, true to start in insert mode at the end of the text.
--- - `on_save`, called with the buffer's lines on each `:w`. It returns an error message when
---   the comment can't be saved, which keeps the buffer modified so `:wq` leaves it open.
function M.open(options)
	opened = opened + 1
	local buf = vim.api.nvim_create_buf(false, false)
	vim.api.nvim_buf_set_name(buf, ('plan-review://%s/comment-%d'):format(options.name, opened))
	vim.bo[buf].buftype = 'acwrite'
	vim.bo[buf].bufhidden = 'wipe'
	vim.bo[buf].swapfile = false
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, options.lines)
	vim.bo[buf].modified = false
	vim.bo[buf].filetype = 'markdown'

	vim.api.nvim_create_autocmd('BufWriteCmd', {
		buffer = buf,
		callback = function()
			local message = options.on_save(vim.api.nvim_buf_get_lines(buf, 0, -1, false))
			if message then
				vim.notify(message, vim.log.levels.ERROR)
				return
			end
			vim.bo[buf].modified = false
		end,
	})

	local width = math.max(20, math.min(80, vim.o.columns - 8))
	local height = math.max(3, math.min(12, vim.o.lines - 8))
	local win = vim.api.nvim_open_win(buf, true, {
		relative = 'editor',
		row = math.floor((vim.o.lines - height) / 2) - 1,
		col = math.floor((vim.o.columns - width) / 2),
		width = width,
		height = height,
		style = 'minimal',
		border = 'rounded',
		title = ' ' .. options.title .. ' ',
		title_pos = 'center',
		footer = ' :wq saves · :q! discards ',
		footer_pos = 'center',
	})
	vim.wo[win].wrap = true
	vim.wo[win].linebreak = true

	local last = vim.api.nvim_buf_line_count(buf)
	vim.api.nvim_win_set_cursor(win, { last, 0 })
	if options.insert then
		vim.cmd 'startinsert!'
	end
	return buf
end

return M
