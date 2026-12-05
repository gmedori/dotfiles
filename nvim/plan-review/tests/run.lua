-- Tests for plan-review. Run them from anywhere with:
--
--     nvim --headless --clean -l nvim/plan-review/tests/run.lua
--
-- They need only the Markdown parser that ships with Neovim. The send tests stand in for Pi with
-- a socket server of their own, in a folder under /tmp, since macOS limits socket paths to 103
-- bytes.

local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
vim.opt.rtp:prepend(root)

local review = require 'plan-review'
local comments = require 'plan-review.comments'
review.setup()

--- The window showing the plan, which each review test starts in.
local plan_window

local failures = 0
local function test(name, body)
	local ok, message = pcall(body)
	io.stdout:write((ok and 'ok   ' or 'FAIL ') .. name .. (ok and '' or ('\n     ' .. tostring(message))) .. '\n')
	if not ok then
		failures = failures + 1
	end

	-- A failed test can leave a comment window open, which would break the tests after it.
	for _, win in ipairs(vim.api.nvim_list_wins()) do
		if vim.api.nvim_win_get_config(win).relative ~= '' then
			pcall(vim.api.nvim_win_close, win, true)
		end
	end
	if plan_window and vim.api.nvim_win_is_valid(plan_window) then
		vim.api.nvim_set_current_win(plan_window)
	end
end

local function equal(actual, expected, label)
	if not vim.deep_equal(actual, expected) then
		error(('%s: expected %s, got %s'):format(label or 'value', vim.inspect(expected), vim.inspect(actual)), 2)
	end
end

local notifications = {}
vim.notify = function(message, level)
	notifications[#notifications + 1] = { message = message, level = level }
end
local function last_notification()
	return (notifications[#notifications] or {}).message
end

local sample = {
	'# Plan', -- 0
	'',
	'First paragraph line one', -- 2
	'line two of the paragraph.',
	'',
	'- Item one', -- 5
	'  continues here',
	'  - Nested item', -- 7
	'- Item two', -- 8
	'',
	'1. First', -- 10
	'2. Second',
	'',
	'> Quote line one', -- 13
	'> quote line two',
	'',
	'```lua', -- 16
	'print("hi")',
	'```',
	'',
	'| a | b |', -- 20
	'| - | - |',
	'| 1 | 2 |',
	'',
	'<!-- review', -- 24
	'A comment.',
	'-->',
	'',
	'Last paragraph.', -- 28
}

local function scratch(lines)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].filetype = 'markdown'
	return buf
end

-- Comments

test('parse finds complete comments and strips their indent', function()
	local found = comments.parse { 'text', '  <!-- review', '  > quote', '', '  body', '  -->', '<!-- review', 'unfinished' }
	equal(#found, 1, 'count')
	equal(found[1], { start = 1, finish = 5, indent = '  ', body = { '> quote', '', 'body' } })
end)

test('parse ignores other HTML comments', function()
	equal(comments.parse { '<!-- note -->', '<!-- reviewer', '-->' }, {})
end)

test('format indents the body and trims blank edges', function()
	equal(comments.format({ '', 'one', '', '1. two', '' }, '  '), { '  <!-- review', '  one', '', '  1. two', '  -->' })
end)

test('validate rejects empty comments and comment ends', function()
	equal(comments.validate { '', '  ' }, 'The comment is empty.')
	assert(comments.validate { 'a --> b' }, 'accepted -->')
	assert(comments.validate { 'a --!> b' }, 'accepted --!>')
	equal(comments.validate { 'Fine.', '- a list' }, nil)
end)

test('quote takes the first nonblank line and cuts it short', function()
	equal(comments.quote { '', '  Some text --> here  ' }, '> Some text  here')
	equal(comments.quote { '' }, nil)
	equal(comments.quote { string.rep('é', 90) }, '> ' .. string.rep('é', 80) .. '…')
end)

test('placement puts comments after the block they are about', function()
	local buf = scratch(sample)
	local cases = {
		{ 0, 1, '', 'heading' },
		{ 2, 4, '', 'first line of a paragraph' },
		{ 3, 4, '', 'last line of a paragraph' },
		{ 5, 8, '  ', 'list item with a nested list' },
		{ 6, 8, '  ', 'continuation line of a list item' },
		{ 7, 8, '    ', 'nested list item' },
		{ 8, 9, '  ', 'last list item' },
		{ 10, 11, '   ', 'ordered list item' },
		{ 13, 15, '', 'block quote' },
		{ 17, 19, '', 'fenced code' },
		{ 21, 23, '', 'table' },
		{ 25, 27, '', 'existing comment' },
		{ 28, 29, '', 'last paragraph' },
	}
	for _, case in ipairs(cases) do
		local row, indent = comments.placement(buf, case[1])
		equal({ row, indent }, { case[2], case[3] }, case[4])
	end
end)

test('placement goes after comments that already follow the block', function()
	local buf = scratch { 'Paragraph.', '<!-- review', 'First.', '-->', '<!-- review', 'Second.', '-->', '', 'Next.' }
	equal({ comments.placement(buf, 0) }, { 7, '' })
end)

test('placement puts a comment on a nested item before a paragraph of its parent', function()
	local buf = scratch { '4. Step', '   - First', '   - Second', '', '   Parent paragraph.', '5. Next' }
	equal({ comments.placement(buf, 2) }, { 3, '     ' })
	equal({ comments.placement(buf, 4) }, { 5, '   ' })
end)

test('placement keeps a comment on a quote inside a list item in the item', function()
	local buf = scratch { '- Item', '  > Quoted', '  > more', '- Next' }
	equal({ comments.placement(buf, 1) }, { 3, '  ' })
end)

-- Review mode

local folder = '/tmp/plan-review-test-' .. vim.uv.os_getpid()
vim.fn.delete(folder, 'rf')
vim.fn.mkdir(folder .. '/pi-messages', 'p')
local path = folder .. '/plan.md'

local function disk()
	return vim.fn.readfile(path)
end

local function cursor(row)
	vim.api.nvim_win_set_cursor(0, { row + 1, 0 })
end

local function feed(keys)
	vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

local function is_float(win)
	return vim.api.nvim_win_get_config(win).relative ~= ''
end

local function floats()
	return vim.tbl_filter(is_float, vim.api.nvim_list_wins())
end

local function write_float(lines)
	local win = vim.api.nvim_get_current_win()
	assert(is_float(win), 'no comment window is focused')
	vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
	return win
end

vim.o.wrap = false
vim.fn.writefile(sample, path)
vim.cmd.edit(path)
local plan = vim.api.nvim_get_current_buf()
plan_window = vim.api.nvim_get_current_win()
vim.cmd 'PlanReview'

test('review mode blocks raw edits', function()
	equal(vim.bo[plan].modifiable, false, 'modifiable')
	local ok = pcall(vim.cmd, 'normal! x')
	equal(ok, false, 'normal! x succeeded')
	equal(disk(), sample, 'file')
end)

test('review mode wraps the plan but not other buffers in the window', function()
	equal({ vim.wo.wrap, vim.wo.linebreak }, { true, true }, 'plan')
	local other = vim.api.nvim_create_buf(true, true)
	vim.api.nvim_win_set_buf(0, other)
	equal(vim.wo.wrap, false, 'other buffer')
	vim.api.nvim_win_set_buf(0, plan)
	equal(vim.wo.wrap, true, 'plan again')
end)

test('review mode highlights existing comments', function()
	local marks = vim.api.nvim_buf_get_extmarks(plan, vim.api.nvim_create_namespace 'plan-review', 0, -1, { details = true })
	equal(#marks, 1, 'marks')
	equal({ marks[1][2], marks[1][4].end_row }, { 24, 27 }, 'range')
end)

test('c opens a comment window and :wq saves the comment after the block', function()
	cursor(2)
	feed 'c'
	write_float { 'Split this paragraph.', '', '1. First', '2. Second' }
	vim.cmd 'wq'
	equal(#floats(), 0, 'windows left open')
	equal(vim.list_slice(disk(), 5, 10), {
		'<!-- review',
		'Split this paragraph.',
		'',
		'1. First',
		'2. Second',
		'-->',
	})
	equal(vim.bo[plan].modified, false, 'buffer modified')
	equal(vim.bo[plan].modifiable, false, 'modifiable after save')
end)

test(':q refuses to drop unsaved text and :q! drops it', function()
	local before = disk()
	cursor(0)
	feed 'c'
	write_float { 'Never mind.' }
	local ok = pcall(vim.cmd, 'q')
	equal(ok, false, ':q closed the window')
	vim.cmd 'q!'
	equal(#floats(), 0, 'windows left open')
	equal(disk(), before, 'file')
end)

test(':w twice from one window replaces the comment', function()
	cursor(0)
	feed 'c'
	write_float { 'Rename the plan.' }
	vim.cmd 'w'
	write_float { 'Rename the plan to something specific.' }
	vim.cmd 'wq'
	equal(vim.list_slice(disk(), 2, 4), { '<!-- review', 'Rename the plan to something specific.', '-->' })
	equal(#comments.parse(disk()), 3, 'comments')
end)

test('a comment containing --> stays open and unsaved', function()
	local before = disk()
	cursor(0)
	feed 'c'
	local win = write_float { 'This --> breaks it.' }
	vim.cmd 'wq'
	equal(vim.api.nvim_win_is_valid(win), true, 'window closed')
	equal(disk(), before, 'file')
	vim.cmd 'q!'
end)

test('<CR> edits the comment under the cursor', function()
	local row = comments.parse(disk())[1].start
	cursor(row + 1)
	feed '<CR>'
	equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), { 'Rename the plan to something specific.' }, 'body')
	write_float { 'Rename it.' }
	vim.cmd 'wq'
	equal(comments.parse(disk())[1].body, { 'Rename it.' })
end)

test('c on a selection quotes its first line', function()
	cursor(vim.fn.index(disk(), '- Item one'))
	feed 'Vjc'
	equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), { '> - Item one', '' }, 'window text')
	write_float { '> - Item one', 'Merge these items.' }
	vim.cmd 'wq'
	local lines = disk()
	local comment = comments.at(lines, vim.fn.index(lines, '  - Nested item') + 1)
	assert(comment, 'no comment after the item')
	equal({ comment.indent, comment.body }, { '  ', { '> - Item one', 'Merge these items.' } })
end)

test('dd deletes the comment under the cursor', function()
	local before = #comments.parse(disk())
	local row = comments.parse(disk())[1].start
	cursor(row)
	feed 'dd'
	equal(#comments.parse(disk()), before - 1, 'comments')
	equal(disk()[1], '# Plan', 'first line')
end)

test(']r and [r jump between comments', function()
	local found = comments.parse(disk())
	cursor(0)
	feed ']r'
	equal(vim.api.nvim_win_get_cursor(0)[1] - 1, found[1].start, 'next')
	feed ']r'
	equal(vim.api.nvim_win_get_cursor(0)[1] - 1, found[2].start, 'next again')
	feed '[r'
	equal(vim.api.nvim_win_get_cursor(0)[1] - 1, found[1].start, 'previous')
end)

test('the buffer reloads when the file changes on disk, still read-only', function()
	local lines = disk()
	table.insert(lines, 1, '<!-- added by the agent -->')
	vim.fn.writefile(lines, path)
	local reloaded = vim.wait(3000, function()
		return vim.api.nvim_buf_get_lines(plan, 0, 1, false)[1] == '<!-- added by the agent -->'
	end, 20)
	equal(reloaded, true, 'reloaded')
	equal(vim.bo[plan].modifiable, false, 'modifiable')
	assert(review.state(plan), 'review mode ended')
end)

test('a new comment finds its line again after the file changes', function()
	local row = vim.fn.index(disk(), 'Last paragraph.')
	cursor(row)
	feed 'c'
	write_float { 'Expand this.' }
	local lines = disk()
	table.insert(lines, 1, '<!-- another line from the agent -->')
	vim.fn.writefile(lines, path)
	vim.cmd 'wq'
	lines = disk()
	local last = vim.fn.index(lines, 'Last paragraph.')
	equal(vim.list_slice(lines, last + 2, last + 4), { '<!-- review', 'Expand this.', '-->' })
end)

-- Sending to Pi

vim.env.TMPDIR = folder
local session_id = 'test-session'
vim.env.PI_SESSION_ID = session_id

local received, client = '', nil
local server = assert(vim.uv.new_pipe(false))
assert(server:bind(folder .. '/pi-messages/' .. session_id .. '.sock'))
server:listen(4, function()
	client = assert(vim.uv.new_pipe(false))
	server:accept(client)
	client:read_start(function(_, chunk)
		if chunk then
			received = received .. chunk
			if received:find('\n', 1, true) then
				client:write '{"status":"queued"}\n'
			end
		end
	end)
end)

test('<C-s> sends the review and blocks comments until Pi settles', function()
	feed '<C-s>'
	equal(vim.wait(3000, function()
		return last_notification() == 'Pi is busy, so it will read the review next.'
	end, 20), true, 'queued notice')
	equal(review.state(plan).waiting, true, 'waiting')
	local request = vim.json.decode(received:sub(1, received:find('\n', 1, true) - 1))
	equal({ request.deliverAs, request.waitForSettle }, { 'followUp', true }, 'request')
	assert(request.text:find(path, 1, true), 'message is missing the plan path')
	assert(request.text:find('plan-review skill', 1, true), 'message is missing the skill')

	local windows = #vim.api.nvim_list_wins()
	feed 'c'
	equal(#vim.api.nvim_list_wins(), windows, 'opened a comment window while waiting')
	equal(last_notification(), 'Pi is still revising the plan.', 'notice')

	client:write('{"status":"settled","aborted":false}\n', function()
		client:close()
	end)
	equal(vim.wait(3000, function()
		return not review.state(plan).waiting
	end, 20), true, 'still waiting')
	equal(last_notification(), 'Pi finished revising the plan.', 'notice')
end)

test('a session that is not listening reports an error and asks next time', function()
	server:close()
	vim.env.PI_SESSION_ID = 'missing-session'
	review.state(plan).session_id = nil
	feed '<C-s>'
	equal(vim.wait(3000, function()
		return (last_notification() or ''):find("isn't listening", 1, true) ~= nil
	end, 20), true, 'error notice')
	equal(review.state(plan).waiting, false, 'waiting')
	equal(review.state(plan).skip_environment, true, 'skips PI_SESSION_ID next time')
end)

test('<C-s> with no comments sends nothing', function()
	local buf = vim.api.nvim_get_current_buf()
	local lines = vim.tbl_filter(function(line)
		return line ~= ''
	end, { 'Just a plan.' })
	local other = folder .. '/empty.md'
	vim.fn.writefile(lines, other)
	vim.cmd.edit(other)
	vim.cmd 'PlanReview'
	feed '<C-s>'
	equal(last_notification(), 'There are no comments to send.')
	vim.cmd.buffer(buf)
end)

if not server:is_closing() then
	server:close()
end
vim.fn.delete(folder, 'rf')
io.stdout:write(failures == 0 and 'all passed\n' or (failures .. ' failed\n'))
os.exit(failures == 0 and 0 or 1)
