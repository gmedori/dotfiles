-- gitsigns provides a git gutter showing which lines have a git status associated with them
return {
	'lewis6991/gitsigns.nvim',
	opts = {
		on_attach = function(bufnr)
			local gs = require('gitsigns')
			vim.keymap.set('n', 'gn', function() gs.nav_hunk('next') end, { buffer = bufnr, desc = 'Go to next git chunk' })
			vim.keymap.set('n', 'gp', function() gs.nav_hunk('prev') end, { buffer = bufnr, desc = 'Go to prev git chunk' })
			-- diffthis closes the unified view when one is already open, so the same call toggles the diff on and off.
			vim.keymap.set('n', '<leader>gd', function() gs.diffthis(nil, { unified = true }) end, { buffer = bufnr, desc = '[G]it [D]iff inline (toggle)' })
		end,
	},
}
