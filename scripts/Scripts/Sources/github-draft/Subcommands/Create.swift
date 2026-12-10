import ArgumentParser
import CommandKit
import Foundation

/// Opens the pull request or files the issues that `prepare` staged.
struct Create: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Opens the pull request or files the issues that `prepare` staged.",
		discussion: """
			`create` reads from the staging folder whether it holds a PR draft or a
			batch of issue drafts.

			PULL REQUESTS
			  `create` runs `gh pr create` from the staging folder with the draft's repo,
			  base, branch, title, and staged body, and passes each staged file to
			  `--attach`. `gh` uploads the files and points their references in the body
			  at the uploads. Then `create` reads the pull request's body back. A
			  reference that still points at a staged file means its upload failed, and
			  `create` tries those files once more with `gh pr edit`.

			  Each `--label` goes to `gh pr create` too. A label that doesn't exist in the
			  repo makes `gh` stop before it opens the pull request.

			  It prints JSON with the pull request's `url`, the number of attachments
			  `uploaded`, and the vault paths of the ones that `failed`. When `gh` doesn't
			  open a pull request, `url` is missing and `error` has what `gh` printed.
			  When every upload worked, `create` deletes the staging folder. It exits 1
			  when an upload still failed or no pull request was opened.

			ISSUES
			  `create` files the batch in order with `gh issue create`, passing each
			  issue's title, body, labels, assignees, `--parent`, `--blocked-by`, and
			  `--attach`. A link to a draft filed earlier in the batch is filled in
			  first. Uploads are checked and retried once, with `gh issue edit`, as for a
			  pull request. As soon as an issue opens, its draft gets `status: submitted`
			  and an `issue` link, and a draft that already has one isn't filed again.
			  So after a run that stops partway, run `create` again. When an issue
			  doesn't open, the run stops there.

			  A batch with a draft that was already filed when `prepare` ran is refused
			  before anything is filed. Update those issues with `update` instead.

			  Once every issue is filed, a second pass edits each issue that links to a
			  draft filed after it, so the link points at the issue. Then, when every
			  upload and link is in, `create` replaces each draft's body with GitHub's
			  copy and deletes the staging folder.

			  It prints JSON with `issues`, each with its `draft`, `title`, `url`,
			  `issue` link text, `already_filed`, `uploaded`, `failed`, and any `error`.
			  `bodies_replaced` says whether every body came back. `trash` lists the full
			  paths of the attachments no note embeds anymore, and `kept` the ones
			  another note still embeds. It exits 1 unless every body came back.
			""",
	)

	@Argument(help: "The staging folder, which `prepare` prints as `stage_dir`.")
	var stageDir: String

	@Flag(help: "Open the pull request as a draft.")
	var draft = false

	@Option(name: .customLong("label"), help: "Add this label to the pull request. Repeat it for more labels.")
	var labels: [String] = []

	func run() async throws {
		let stageDirectory = URL(filePath: stageDir, directoryHint: .isDirectory, relativeTo: .currentDirectory())
			.absoluteURL
			.standardizedFileURL

		if let batch = try IssueStaging.loadManifest(from: stageDirectory) {
			guard !draft, labels.isEmpty else {
				throw ValidationError(
					"`--draft` and `--label` are only for pull requests. An issue's labels come from its draft."
				)
			}

			let created = try await IssueCreator(gh: GitHubCLI()).create(batch, in: stageDirectory)
			try print(JSON.encode(created))
			if !created.bodiesReplaced {
				throw ExitCode.failure
			}
			return
		}

		let prepared = try Staging.loadManifest(from: stageDirectory)
		let created = try await PullRequestCreator(gh: GitHubCLI()).create(
			prepared,
			in: stageDirectory,
			asDraft: draft,
			labels: labels,
		)
		try print(JSON.encode(created))
		if created.url == nil || !created.failed.isEmpty {
			throw ExitCode.failure
		}
	}
}
