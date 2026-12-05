local selected = "badwolf"

return {
	{
		"neanias/everforest-nvim",
		version = false,
		lazy = selected ~= "everforest",
		priority = 1000, -- make sure to load this before all the other start plugins
		-- Optional; default configuration will be used if setup isn't called.
		config = function()
			if selected == "everforest" then
				require("everforest").load() -- Enable the colorscheme
			end
		end,
	},
	{
		"sjl/badwolf",
		lazy = selected ~= "badwolf",
		priority = 1000,
		config = function()
			if selected == "badwolf" then
				vim.cmd.colorscheme("badwolf")

				-- Badwolf only styles Vim's regex markdown syntax groups, so the
				-- treesitter groups that markdown buffers use are linked to them.
				local markdown_links = {
					["@markup.raw"] = "markdownCode",
					["@markup.raw.block"] = "markdownCodeBlock",
					["@markup.strong"] = "markdownBold",
					["@markup.link.label"] = "markdownLinkText",
					["@markup.link.url"] = "markdownUrl",
				}
				for level = 1, 6 do
					markdown_links["@markup.heading." .. level] = "markdownH" .. level
				end
				for group, target in pairs(markdown_links) do
					vim.api.nvim_set_hl(0, group, { link = target })
				end
			end
		end,
	},
}
