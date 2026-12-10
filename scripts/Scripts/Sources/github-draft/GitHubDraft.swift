import ArgumentParser

@main
struct GitHubDraft: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "github-draft",
		abstract: "Opens a pull request, or files or updates issues, from drafts in the vault, with their images and videos.",
		discussion: """
			A draft is a Markdown note whose `type` is `pr draft` or `issue draft`. A PR
			draft has `repo`, `branch`, and `base` in its frontmatter. An issue draft has
			`repo`, and can have `labels`, `assignees` (GitHub logins), `parent`, and
			`blocked by`. Each of the last two is a wiki link to another issue draft or
			a link to an issue on GitHub. A draft's first `# ` line is the title, and
			everything after that line is the body.

			`prepare` stages a PR draft, or a batch of issue drafts along with the
			unfiled drafts they link to, and the images and videos they embed. `create`
			opens the pull request with `gh pr create --attach`, or files the issues
			with `gh issue create --attach`, which uploads them. A filed issue draft
			gets `status: submitted` and an `issue` link, and its links in other drafts
			become links to the issue. `update` edits filed issues from their staged
			drafts with `gh issue edit --attach`, once `prepare` has read what they
			hold on GitHub. Each of `create` and `update` brings GitHub's copy of each
			body back into its draft.

			SKILLS
			  submit-pr         `Skills/submit-pr/SKILL.md` in the vault runs `prepare`
			                    on a PR draft, shows the result for approval, and then
			                    runs `create`. When the PR's quest links an item in an
			                    issue, it replaces the item's write-up in the issue's
			                    draft with a link to the PR, runs `prepare` on that
			                    draft, shows the change, and runs `update`.
			  submit-issue      `Skills/submit-issue/SKILL.md` in the vault runs
			                    `prepare` on issue drafts, shows the batch for
			                    approval, runs `create`, and moves the attachments in
			                    `trash` to the Trash. For a draft that's already filed,
			                    it shows the change and runs `update` instead.
			  shutdown-routine  `Skills/shutdown-routine/SKILL.md` in the vault checks
			                    off the item for a merged PR in its issue's draft, runs
			                    `prepare` on that draft, shows the change, and runs
			                    `update`.

			The skills read the JSON that `prepare`, `create`, and `update` print, so
			update them along with any change to their options or output.
			""",
		subcommands: [Prepare.self, Create.self, Update.self],
	)
}
