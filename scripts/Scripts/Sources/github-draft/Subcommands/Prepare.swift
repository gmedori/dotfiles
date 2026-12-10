import ArgumentParser
import CommandKit
import Foundation

/// Stages a PR draft or a batch of issue drafts for `create` and prints what it found.
struct Prepare: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Stages drafts and their images and videos, and prints what it found as JSON.",
		discussion: """
			`prepare` takes one PR draft, or any number of issue drafts, and reads each
			one's kind from its `type`. It copies each image and video the drafts embed
			into a staging folder under the system temp folder, with names that have
			no spaces. It writes each body there as `body.md`, with each embed rewritten
			as a Markdown image that points at its copy, like `![Alt text](./01-shot.png)`.
			It saves what it found for `create`. Running it again replaces the folder.

			An embed is an Obsidian embed, like `![[shot.png]]` or
			`![[shot.png|Alt text]]`, or a Markdown image, like
			`![Alt text](assets/shot.png)`. Links resolve the way Obsidian resolves them.
			Embeds in code and HTML comments, and images that point at a URL, stay as
			written. An image's alt text comes from `--alt`, then the embed, then a bold
			label line directly above it.

			A wiki link in a body, like `[[Draft]]` or `[[Draft|the list]]`, has to point
			at an issue draft, since GitHub can't open any other note. A filed draft's
			link becomes a link to its issue. In a PR draft, a link to an unfiled issue
			draft is an error.

			ISSUE DRAFTS
			  `prepare` adds every unfiled issue draft that the named drafts link to,
			  through `parent`, `blocked by`, or the body, and every draft those link to.
			  It orders the batch so that parents and blockers are filed first, and
			  reports a cycle among them as an error. It checks each issue's labels
			  against its repo's labels with `gh label list`. A link in a body to a draft
			  in the batch is filled in by `create`. Attachments are numbered across the
			  whole batch, so `--alt` works the same as for a PR draft.

			  A named draft that's already filed is staged for `update`, which updates its
			  issue. `prepare` reads the issue's title and body with `gh issue view`, and
			  saves the body beside the staged one. `create` won't file a batch that has
			  a filed draft, and `update` won't update a batch that has an unfiled one.

			JSON FOR A PR DRAFT
			  errors              Missing frontmatter, the embeds that can't be staged,
			                      and the links that can't point at an issue. Those
			                      stay in the body as written.
			  warnings            Files over GitHub's size limits.
			  placeholders        The labels of `<!-- TODO: … -->` lines.
			  attachments         Each file's number, kind, vault path, staged path,
			                      and alt text.
			  needs_alt           The numbers of images without alt text.
			  gh_supports_attach  Whether `gh` has `--attach`, when there are
			                      attachments.
			  stage_dir           The staging folder, which `create` takes.
			  body_file           The staged body.

			JSON FOR ISSUE DRAFTS
			  errors              Every problem that stops the batch, each naming its
			                      draft, from frontmatter to links, cycles, labels,
			                      and filed issues that couldn't be read.
			  warnings            Files over GitHub's size limits, drafts already
			                      filed, and repos whose labels couldn't be read.
			  added               The vault paths of the drafts `prepare` added.
			  issues              The batch in filing order. Each has its `number`,
			                      `draft` path, `title`, `repo`, `labels`, `assignees`,
			                      `parent` and `blocked_by` (each a `draft` path or an
			                      `issue` URL), `filed` when it already was,
			                      `attachments`, `placeholders`, and `body_file`. A
			                      filed issue also has `current_title` and
			                      `current_body_file`, from GitHub, and `changed`,
			                      which says whether the draft's title or body
			                      differs from them.
			  needs_alt           The numbers of images without alt text.
			  gh_supports_attach  Whether `gh issue create` has `--attach`, when there
			                      are attachments.
			  stage_dir           The staging folder, which `create` takes.
			""",
	)

	@Argument(help: "The PR draft's Markdown file, or the issue drafts' files.")
	var drafts: [String]

	@Option(
		name: .customLong("alt"),
		help: ArgumentHelp(
			"Alt text for attachment N, used over any the draft gives it. Repeat it for more attachments.",
			valueName: "N=TEXT",
		),
	)
	var alt: [String] = []

	func validate() throws {
		guard !drafts.isEmpty else {
			throw ValidationError("Name a PR draft or one or more issue drafts.")
		}

		_ = try altOverrides()
	}

	func run() async throws {
		let files = drafts.map { URL(filePath: $0, relativeTo: .currentDirectory()).absoluteURL.standardizedFileURL }
		var kinds: [Draft.Kind] = []
		for file in files {
			guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
				throw RuntimeError("There's no draft at \(file.path(percentEncoded: false)).")
			}
			guard let kind = try Draft.parse(String(contentsOf: file, encoding: .utf8)).kind else {
				throw RuntimeError(
					"\(file.lastPathComponent) has no `type` of `pr draft` or `issue draft`, "
						+ "so it isn't clear which kind of draft it is."
				)
			}

			kinds.append(kind)
		}

		let gh = GitHubCLI()
		switch Set(kinds) {
			case [.pullRequest] where files.count == 1:
				var prepared = try Staging.prepare(
					draft: files[0],
					altOverrides: altOverrides(),
					stageDirectory: Staging.directory(for: files[0]),
				)
				if !prepared.attachments.isEmpty {
					prepared.ghSupportsAttach = await gh.supportsAttach()
				}
				try Staging.saveManifest(prepared)
				try print(JSON.encode(prepared))
			case [.pullRequest]:
				throw RuntimeError("`prepare` takes one PR draft at a time.")
			case [.issue]:
				var batch = try IssueStaging.prepare(
					drafts: files,
					altOverrides: altOverrides(),
					stageDirectory: Staging.directory(for: files[0]),
				)
				await IssueStaging.checkLabels(&batch, gh: gh)
				await IssueStaging.readFiledIssues(&batch, gh: gh)
				if batch.issues.contains(where: { !$0.attachments.isEmpty }) {
					batch.ghSupportsAttach = await gh.supportsAttach(creating: "issue")
				}
				try IssueStaging.saveManifest(batch)
				try print(JSON.encode(batch))
			default:
				throw RuntimeError(
					"`prepare` takes one PR draft, or any number of issue drafts, but not both kinds at once."
				)
		}
	}
}

// MARK: - Private Helpers

extension Prepare {
	/// The `--alt` values by attachment number, with their text cleaned the way alt text from the
	/// draft is.
	private func altOverrides() throws -> [Int: String] {
		var overrides: [Int: String] = [:]
		for value in alt {
			let parts = value.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
			guard
				parts.count == 2,
				let number = Int(parts[0].trimmingCharacters(in: .whitespaces)),
				let text = BodyRewriter.cleanAlt(String(parts[1]))
			else {
				throw ValidationError(
					"`--alt` takes N=TEXT, like `--alt '2=Share sheet in dark mode'`, not `\(value)`."
				)
			}

			overrides[number] = text
		}
		return overrides
	}
}
