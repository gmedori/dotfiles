import ArgumentParser

@main
struct GitHubDraft: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "github-draft",
		abstract: "Opens a pull request or files issues from drafts in the vault, with their images and videos.",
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
			become links to the issue.

			SKILLS
			  submit-pr     `Skills/submit-pr/SKILL.md` in the vault runs `prepare` on
			                a PR draft, shows the result for approval, and then runs
			                `create`.
			  submit-issue  `Skills/submit-issue/SKILL.md` in the vault runs `prepare`
			                on issue drafts, shows the batch for approval, runs
			                `create`, and moves the attachments in `trash` to the
			                Trash.

			Both skills read the JSON that `prepare` and `create` print, so update them
			along with any change to their options or output.
			""",
		subcommands: [Prepare.self, Create.self],
	)
}
