-- plan-review reviews a Markdown plan with comments and sends them to Pi. It lives in this repo,
-- in nvim/plan-review, and loads the first time `:PlanReview` runs.
return {
	dir = vim.fn.stdpath 'config' .. '/plan-review',
	name = 'plan-review',
	cmd = 'PlanReview',
	config = function()
		require('plan-review').setup()
	end,
}
