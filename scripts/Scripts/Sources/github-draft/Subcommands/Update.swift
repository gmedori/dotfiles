import ArgumentParser
import CommandKit
import Foundation

/// Updates the filed issues that `prepare` staged from their drafts.
struct Update: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Updates the filed issues that `prepare` staged, from their drafts' titles and bodies.",
		discussion: """
			`update` takes the staging folder that `prepare` printed for issue drafts
			that are already filed, with `status: submitted` and an `issue` link. For
			those drafts, `prepare` also reads each issue's title and body from GitHub.
			It saves the body as `current_body_file`, beside the staged `body_file`, and
			sets `changed` when the draft's title or body differs from the issue's.
			Show the change from those before running `update`.

			For each issue whose `changed` is true, `update` first reads the issue again.
			When its title or body changed on GitHub after `prepare` read it, `update`
			leaves it alone and reports an error, so that change isn't undone unseen.
			Otherwise it runs `gh issue edit` from the issue's staging folder with the
			draft's title and staged body, and passes each staged file to `--attach`.
			Labels, assignees, parent, and blockers stay as they are on GitHub. Uploads
			are checked and retried once, as `create` does. When every issue is updated
			with every upload in, `update` replaces each updated draft's body with
			GitHub's copy and deletes the staging folder.

			Every draft in the batch has to be filed. `prepare` adds an unfiled draft
			when a filed one links to it, and then `update` stops before it changes
			anything. File the unfiled drafts with `create` first, then run `prepare`
			again.

			It prints JSON with `issues`, each with its `draft`, `title`, `url`, `issue`
			link text, `updated`, `uploaded`, `failed`, and any `error`. `updated` is
			false for an issue with nothing to change. `bodies_replaced` says whether
			every draft now holds its issue's body. `trash` lists the full paths of the
			attachments no note embeds anymore, and `kept` the ones another note still
			embeds. It exits 1 unless every body came back.

			SKILLS
			  submit-issue      Updates a filed issue from its draft.
			  submit-pr         Updates an issue after replacing an item's write-up in
			                    its draft with a link to the pull request.
			  shutdown-routine  Updates an issue after checking off the item for a
			                    merged pull request in its draft.
			""",
	)

	@Argument(help: "The staging folder, which `prepare` prints as `stage_dir`.")
	var stageDir: String

	func run() async throws {
		let stageDirectory = URL(filePath: stageDir, directoryHint: .isDirectory, relativeTo: .currentDirectory())
			.absoluteURL
			.standardizedFileURL

		guard let batch = try IssueStaging.loadManifest(from: stageDirectory) else {
			throw RuntimeError(
				"\(stageDirectory.path(percentEncoded: false)) doesn't hold issue drafts from `github-draft prepare`. "
					+ "`update` only updates issues."
			)
		}

		let updated = try await IssueUpdater(gh: GitHubCLI()).update(batch, in: stageDirectory)
		try print(JSON.encode(updated))
		if !updated.bodiesReplaced {
			throw ExitCode.failure
		}
	}
}
