-- Review comments are HTML comments in the plan itself, so the agent reads each one next to
-- the text it's about. A comment starts with a line holding only `<!-- review` and ends at the
-- next line holding `-->`, both indented to match the block the comment belongs to:
--
--     <!-- review
--     > First line of the selection, on comments about a selection
--     Comment text, in any Markdown.
--     -->
--
-- CommonMark ends an HTML comment block at the first line containing `-->`, so a comment can
-- hold blank lines, lists, and paragraphs, but never `-->` itself.

local M = {}

M.header = '<!-- review'
M.footer = '-->'

--- The longest selection quote, in characters, before it's cut off with an ellipsis.
local max_quote_length = 80

local function is_blank(line)
	return line == nil or line:match '^%s*$' ~= nil
end

local function strip_indent(line, indent)
	if line:sub(1, #indent) == indent then
		return line:sub(#indent + 1)
	end
	return (line:gsub('^%s+', ''))
end

--- Returns every complete review comment in `lines`, in order. Each comment has 0-based
--- `start` and `finish` rows, the `indent` of its header, and its `body` lines without that
--- indent. A header with no `-->` after it isn't a comment.
function M.parse(lines)
	local found = {}
	local row = 1
	while row <= #lines do
		local indent = lines[row]:match '^(%s*)<!%-%- review%s*$'
		local finish
		if indent then
			for candidate = row + 1, #lines do
				if lines[candidate]:find('-->', 1, true) then
					finish = candidate
					break
				end
			end
		end

		if finish then
			local body = {}
			for index = row + 1, finish - 1 do
				body[#body + 1] = strip_indent(lines[index], indent)
			end
			found[#found + 1] = { start = row - 1, finish = finish - 1, indent = indent, body = body }
			row = finish + 1
		else
			row = row + 1
		end
	end
	return found
end

--- Returns the comment that covers the 0-based `row`, if any.
function M.at(lines, row)
	for _, comment in ipairs(M.parse(lines)) do
		if comment.start <= row and row <= comment.finish then
			return comment
		end
	end
end

--- Returns the body without its leading and trailing blank lines.
local function trim(body)
	local first, last = 1, #body
	while first <= last and is_blank(body[first]) do
		first = first + 1
	end
	while last >= first and is_blank(body[last]) do
		last = last - 1
	end
	return vim.list_slice(body, first, last)
end

--- Returns an error message when `body` can't be saved as a comment, or nil when it can.
function M.validate(body)
	if #trim(body) == 0 then
		return 'The comment is empty.'
	end
	for _, line in ipairs(body) do
		if line:find('-->', 1, true) or line:find('--!>', 1, true) then
			return "A comment can't contain `-->`, because it would end the comment early."
		end
	end
end

--- Returns the plan lines for a comment with `body`, indented by `indent`.
function M.format(body, indent)
	local lines = { indent .. M.header }
	for _, line in ipairs(trim(body)) do
		lines[#lines + 1] = is_blank(line) and '' or indent .. line
	end
	lines[#lines + 1] = indent .. M.footer
	return lines
end

--- Returns the quote line that opens a comment on `text`, the selected lines, or nil when
--- nothing was selected. The quote is the first nonblank line, without anything that would end
--- the comment early.
function M.quote(text)
	for _, line in ipairs(text) do
		if not is_blank(line) then
			line = vim.trim(line):gsub('%-%-!?>', '')
			if vim.fn.strchars(line) > max_quote_length then
				line = vim.fn.strcharpart(line, 0, max_quote_length) .. '…'
			end
			return '> ' .. line
		end
	end
end

--- Returns the 0-based row of a node's last nonblank line. Tree-sitter ends most Markdown
--- blocks on the row after them, at column 0 or, when a less indented block follows a nested
--- list item, inside that block's indent. A node that ends before any text on its end row
--- doesn't hold that row. List items can also include trailing blank lines.
local function last_row(node, lines)
	local start_row, _, end_row, end_col = node:range()
	local last = end_row
	if end_row > start_row and is_blank((lines[end_row + 1] or ''):sub(1, end_col)) then
		last = end_row - 1
	end
	while last > start_row and is_blank(lines[last + 1]) do
		last = last - 1
	end
	return last
end

--- Returns the indent that keeps a comment inside `item`, a `list_item` node, which is the
--- column where the item's content starts after its marker.
local function content_indent(item)
	for child in item:iter_children() do
		if child:type():match '^list_marker' then
			local _, _, _, marker_end = child:range()
			return string.rep(' ', marker_end)
		end
	end
	return ''
end

--- Returns where a comment on the 0-based `row` of `buf` goes, as the 0-based row to insert it
--- at and the indent for its lines.
---
--- A comment goes after the block holding `row`, because a line inserted inside a fenced code
--- block, a table, or a paragraph changes that block. In a block quote, it goes after the
--- outermost quote, since an unquoted line ends the quote. In a list item, it goes after the
--- innermost item, indented to the item's content so the list stays whole. When other comments
--- already follow the block, the new one goes after them.
function M.placement(buf, row)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	vim.treesitter.get_parser(buf, 'markdown'):parse()

	local column = (lines[row + 1] or ''):find '%S'
	local node = vim.treesitter.get_node {
		bufnr = buf,
		pos = { row, column and column - 1 or 0 },
		lang = 'markdown',
		ignore_injections = true,
	}

	-- Walk from the innermost node out, noting the outermost block quote, the list items, and
	-- the top-level block, the child of a section or the document.
	local outer_quote, items, top_block = nil, {}, nil
	while node do
		local kind = node:type()
		local parent = node:parent()
		if kind == 'block_quote' then
			outer_quote = node
			items = {}
		elseif kind == 'list_item' then
			items[#items + 1] = node
		end
		if not top_block and kind ~= 'section' and parent and (parent:type() == 'section' or parent:type() == 'document') then
			top_block = node
		end
		node = parent
	end

	-- `items` holds only the list items outside `outer_quote`, innermost first, because each
	-- quote resets it.
	local target, indent
	if outer_quote then
		target = outer_quote
		indent = items[1] and content_indent(items[1]) or ''
	elseif items[1] then
		target = items[1]
		indent = content_indent(items[1])
	else
		target = top_block
		indent = ''
	end

	local insert_row = target and last_row(target, lines) + 1 or row + 1
	local following = true
	while following do
		following = false
		for _, comment in ipairs(M.parse(lines)) do
			if comment.start == insert_row then
				insert_row = comment.finish + 1
				following = true
			end
		end
	end
	return insert_row, indent
end

return M
