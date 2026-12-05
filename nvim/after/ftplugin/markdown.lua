-- This file lives in `after/` because the runtime markdown ftplugin sets
-- `formatlistpat` and would overwrite ours if it ran later.

-- `list:-1` indents a wrapped list item to the end of the `formatlistpat`
-- match, so wrapped lines line up with the item's text.
vim.opt_local.breakindentopt = 'list:-1'

-- The pattern is the runtime default with an optional task checkbox after
-- each list marker, so wrapped tasks line up with the text after `[ ]`.
vim.opt_local.formatlistpat = [=[^\s*\d\+\.\s\+\(\[.\]\s\+\)\=\|^\s*[-*+]\s\+\(\[.\]\s\+\)\=\|^\[^\ze[^\]]\+\]:\&^.\{4\}]=]
