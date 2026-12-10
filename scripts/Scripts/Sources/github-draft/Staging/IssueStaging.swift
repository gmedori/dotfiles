import CommandKit
import Foundation

/// Stages a batch of issue drafts for `create`, with a folder for each issue.
enum IssueStaging {
	/// The file name `prepare` saves a batch as, which `create` reads and which tells a batch's
	/// staging folder apart from a pull request's.
	static let manifestFileName = "issues.json"
	/// The most labels `prepare` reads from a repo to check a batch's labels against.
	static let labelLimit = 1000
	/// The most characters of a draft's name that its staging folder's name keeps.
	static let folderNameLimit = 60
	/// The file in a filed issue's staging folder that holds the body the issue has on GitHub.
	static let currentBodyFileName = "current.md"

	/// Collects the batch that starts with `drafts`, replaces the staging folder with a fresh one, and
	/// stages each issue's attachments and body in a folder of its own. It doesn't check labels or
	/// save the manifest, since `prepare` asks `gh` about labels and attachments first.
	static func prepare(
		drafts: [URL],
		altOverrides: [Int: String],
		stageDirectory: URL,
	) throws -> PreparedIssueBatch {
		guard let first = drafts.first, let vault = VaultFiles.containing(first) else {
			throw RuntimeError(
				"\(drafts.first?.path(percentEncoded: false) ?? "The draft") isn't in an Obsidian vault."
			)
		}

		for draft in drafts where VaultFiles.containing(draft)?.root != vault.root {
			throw RuntimeError(
				"\(draft.path(percentEncoded: false)) isn't in the same vault as \(first.lastPathComponent)."
			)
		}

		let batch = IssueBatch(named: drafts.map(VaultFiles.canonical), in: vault)
		var errors = batch.errors
		var warnings = batch.warnings
		let unfiled = Set(batch.members.filter { $0.draft.filedIssue == nil }.map(\.file))
		let path = { (file: URL) in vault.relativePath(of: file) }

		try Staging.replaceDirectory(stageDirectory)
		var issues: [PreparedIssue] = []
		var needsAlt: [Int] = []
		var attachmentNumbers: [Int] = []
		for (index, member) in batch.members.enumerated() {
			let number = index + 1
			let issueDirectory = stageDirectory.appending(
				path: "\(Staging.numbered(number))-\(BodyRewriter.slug(member.name, limit: folderNameLimit))",
				directoryHint: .isDirectory,
			)
			try FileManager.default.createDirectory(at: issueDirectory, withIntermediateDirectories: true)

			let rewriter = BodyRewriter(
				noteDirectory: member.file.deletingLastPathComponent(),
				vault: vault,
				altOverrides: altOverrides,
				batch: unfiled,
				firstNumber: attachmentNumbers.count + 1,
			)
			let result = rewriter.rewrite(member.draft.bodyLines, startLine: member.draft.bodyStartLine)
			let (bodyFile, sizeWarnings) = try Staging.stage(result, in: issueDirectory)
			errors += result.errors.map { "`\(member.name)`: \($0)" }
			warnings += sizeWarnings
			attachmentNumbers += result.attachments.map(\.number)
			if member.draft.filedIssue == nil {
				needsAlt += result.attachments.filter { $0.kind == .image && $0.alt == nil }.map(\.number)
			}

			issues.append(PreparedIssue(
				number: number,
				draft: path(member.file),
				title: member.draft.title,
				repo: member.draft.repo,
				labels: member.draft.labels,
				assignees: member.draft.assignees,
				parent: member.parent.map { target(of: $0, path: path) },
				blockedBy: member.blockedBy.map { target(of: $0, path: path) },
				filed: member.draft.filedIssue?.url,
				attachments: result.attachments,
				placeholders: result.placeholders,
				stageDir: issueDirectory.path(percentEncoded: false),
				bodyFile: bodyFile.path(percentEncoded: false),
			))
		}

		let unknown = Set(altOverrides.keys).subtracting(attachmentNumbers).sorted()
		if !unknown.isEmpty {
			let numbers = Staging.list(unknown.map { "\($0)" })
			errors.append("`--alt` gives alt text for \(numbers), but the batch has no attachment with that number.")
		}

		return PreparedIssueBatch(
			ok: errors.isEmpty,
			errors: errors,
			warnings: warnings,
			needsAlt: needsAlt,
			added: batch.members.filter { !$0.wasNamed }.map { path($0.file) },
			issues: issues,
			vault: vault.root.path(percentEncoded: false),
			stageDir: stageDirectory.path(percentEncoded: false),
		)
	}

	/// Checks the labels of each issue still to be filed against the labels its repo has, since `gh`
	/// stops before it files an issue with a label the repo doesn't have. A repo whose labels can't be
	/// read gets a warning instead.
	static func checkLabels(_ batch: inout PreparedIssueBatch, gh: GitHubCLI) async {
		var labelsByRepo: [String: Set<String>] = [:]
		var unreadable: Set<String> = []
		for issue in batch.issues where issue.filed == nil && !issue.labels.isEmpty {
			guard let repo = issue.repo, !unreadable.contains(repo) else { continue }

			if labelsByRepo[repo] == nil {
				do {
					labelsByRepo[repo] = try await Set(gh.labels(in: repo, limit: labelLimit).map { $0.lowercased() })
				} catch {
					unreadable.insert(repo)
					batch.warnings.append("The labels in `\(repo)` couldn't be read, so they weren't checked. \(error)")
					continue
				}
			}
			let known = labelsByRepo[repo, default: []]

			for label in issue.labels where !known.contains(label.lowercased()) {
				batch.errors
					.append("`\(IssueBatch.name(of: URL(filePath: issue.draft)))`: `\(repo)` has no `\(label)` label.")
			}
		}
		batch.ok = batch.errors.isEmpty
	}

	/// Reads the title and body of each issue in `batch` that was filed before `prepare` ran, and
	/// saves the body in the issue's staging folder, so the change `update` would make can be shown
	/// first. An issue that can't be read is an error, since `update` compares against it.
	static func readFiledIssues(_ batch: inout PreparedIssueBatch, gh: GitHubCLI) async {
		for index in batch.issues.indices {
			let issue = batch.issues[index]
			guard let url = issue.filed else { continue }

			let name = IssueBatch.name(of: URL(filePath: issue.draft))
			guard let title = issue.title else {
				batch.errors.append("`\(name)`: The draft has no title line starting with `# `.")
				continue
			}

			do {
				let currentTitle = try await gh.issueTitle(url)
				let currentBody = try await gh.issueBody(url)
				let currentBodyFile = URL(filePath: issue.stageDir, directoryHint: .isDirectory)
					.appending(path: currentBodyFileName)
				try currentBody.write(to: currentBodyFile, atomically: true, encoding: .utf8)
				let body = try String(contentsOf: URL(filePath: issue.bodyFile), encoding: .utf8)
				batch.issues[index].currentTitle = currentTitle
				batch.issues[index].currentBodyFile = currentBodyFile.path(percentEncoded: false)
				batch.issues[index].changed = currentTitle != title
					|| DraftFile.cleanedBody(currentBody) != DraftFile.cleanedBody(body)
			} catch {
				batch.errors.append("`\(name)`: Its issue on GitHub couldn't be read. \(error)")
			}
		}
		batch.ok = batch.errors.isEmpty
	}

	/// Saves `batch` as the manifest in its staging folder.
	static func saveManifest(_ batch: PreparedIssueBatch) throws {
		let file = URL(filePath: batch.stageDir, directoryHint: .isDirectory).appending(path: manifestFileName)
		try JSON.encode(batch).write(to: file, atomically: true, encoding: .utf8)
	}

	/// Reads the manifest that `prepare` saved in `stageDirectory`, or `nil` when the folder holds a
	/// pull request's draft instead.
	static func loadManifest(from stageDirectory: URL) throws -> PreparedIssueBatch? {
		let file = stageDirectory.appending(path: manifestFileName)
		guard let data = FileManager.default.contents(atPath: file.path(percentEncoded: false)) else {
			return nil
		}

		return try JSON.decoder().decode(PreparedIssueBatch.self, from: data)
	}
}

// MARK: - Private Helpers

extension IssueStaging {
	private static func target(of reference: IssueBatch.Reference, path: (URL) -> String) -> IssueTarget {
		switch reference {
			case let .draft(file): IssueTarget(draft: path(file))
			case let .issue(issue): IssueTarget(issue: issue.url)
		}
	}
}
