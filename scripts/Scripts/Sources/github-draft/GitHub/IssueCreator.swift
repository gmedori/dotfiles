import CommandKit
import Foundation

/// Files a staged batch of issue drafts in order, and brings each issue's body back into its draft.
///
/// A batch with a draft that was filed before `prepare` ran is refused, since filing doesn't change
/// an issue that's already on GitHub, and replacing that draft's body with GitHub's copy would lose
/// the draft's edits. `IssueUpdater` updates those issues instead.
///
/// For each draft that isn't filed yet, the creator fills in the links to drafts filed before it and
/// runs `gh issue create --attach` from the issue's staging folder, with its title, labels,
/// assignees, parent, and blockers. As soon as an issue opens, its draft gets `status: submitted`
/// and an `issue` link, so a run that stops partway can be run again without filing anything
/// twice. When an issue doesn't open, the run stops, since later issues can name it as their parent
/// or blocker.
///
/// Uploads are checked the way `PullRequestCreator` checks them, with one more try through
/// `gh issue edit`. Once every issue is filed, a second pass fills in the links to drafts that were
/// filed after the issue linking them. When every upload and link is in, each draft's body is
/// replaced with GitHub's copy, and the creator lists the attachments that no note embeds anymore.
struct IssueCreator {
	/// The `gh` that files and edits the issues. Tests swap in a stand-in.
	let gh: GitHubCLI

	/// Files the issues in `batch`, staged in `stageDirectory`. Deletes the staging folder once
	/// every draft holds its issue's body.
	func create(_ batch: PreparedIssueBatch, in stageDirectory: URL) async throws -> CreatedIssues {
		guard batch.ok else {
			throw RuntimeError(
				"`prepare` found errors in this batch, so nothing was filed. Fix the drafts and run `github-draft prepare` again."
			)
		}

		let filed = batch.issues.filter { $0.filed != nil }
		guard filed.isEmpty else {
			let names = filed.map { "`\(IssueBatch.name(of: URL(filePath: $0.draft)))`" }
			throw RuntimeError(
				"\(Staging.list(names)) \(filed.count == 1 ? "is" : "are") already on GitHub, so nothing was filed. "
					+ "Update filed issues with `github-draft update`, and file the rest in a batch without them."
			)
		}

		let vault = VaultFiles(root: URL(filePath: batch.vault, directoryHint: .isDirectory))
		var results: [CreatedIssue] = []
		for issue in batch.issues {
			guard results.allSatisfy({ $0.url != nil }) else {
				results.append(CreatedIssue(
					draft: issue.draft,
					title: issue.title,
					alreadyFiled: false,
					uploaded: 0,
					failed: issue.attachments.map(\.source),
					error: "It wasn't filed, because an issue before it in the batch didn't open.",
				))
				continue
			}

			try await results.append(file(issue, vault: vault))
		}
		guard results.allSatisfy({ $0.url != nil }) else {
			return CreatedIssues(issues: results, bodiesReplaced: false, trash: [], kept: [])
		}

		// `fillLinks` leaves out the body of every issue it records an error on, so when no issue has an
		// error or a failed upload, every body is there.
		let bodies = try await fillLinks(batch, results: &results, vault: vault)
		guard results.allSatisfy({ $0.failed.isEmpty && $0.error == nil }) else {
			return CreatedIssues(issues: results, bodiesReplaced: false, trash: [], kept: [])
		}

		for issue in batch.issues {
			try DraftFile.replaceBody(vault.file(at: issue.draft), with: bodies[issue.draft, default: ""])
		}
		let (trash, kept) = vault.trashAndKept(Set(batch.issues.flatMap { $0.attachments.map(\.source) }).sorted())
		// Ignoring the error here leaves the staging folder in the system temp folder, which macOS
		// clears on its own, and every issue is already filed.
		try? FileManager.default.removeItem(at: stageDirectory)
		return CreatedIssues(issues: results, bodiesReplaced: true, trash: trash, kept: kept)
	}
}

// MARK: - Static Members

extension IssueCreator {
	/// The file in an issue's staging folder that holds its body with the links filled in so far.
	static let createBodyFileName = "body-create.md"
	/// The file in an issue's staging folder that holds the body for a retry.
	static let retryBodyFileName = "body-retry.md"
	/// The file in an issue's staging folder that holds the body for the second pass.
	static let linksBodyFileName = "body-links.md"
}

// MARK: - Private Helpers

extension IssueCreator {
	/// Files `issue` unless its draft is already filed, writes the issue into its draft, and checks
	/// its uploads.
	private func file(_ issue: PreparedIssue, vault: VaultFiles) async throws -> CreatedIssue {
		let draftFile = vault.file(at: issue.draft)
		let directory = URL(filePath: issue.stageDir, directoryHint: .isDirectory)
		var result = CreatedIssue(
			draft: issue.draft,
			title: issue.title,
			alreadyFiled: false,
			uploaded: 0,
			failed: issue.attachments.map(\.source),
		)

		let filed: IssueReference
		if let existing = try Draft.parse(String(contentsOf: draftFile, encoding: .utf8)).filedIssue {
			filed = existing
			result.alreadyFiled = true
		} else {
			guard let repo = issue.repo, let title = issue.title else {
				result.error = "The draft has no title or `repo`. Fix it and run `github-draft prepare` again."
				return result
			}

			var arguments = ["issue", "create", "-R", repo, "--title", title, "--body-file", Self.createBodyFileName]
			arguments += issue.labels.flatMap { ["--label", $0] }
			arguments += issue.assignees.flatMap { ["--assignee", $0] }
			do {
				if let parent = try issue.parent.map({ try url(of: $0, vault: vault) }) {
					arguments += ["--parent", parent]
				}
				let blockers = try issue.blockedBy.map { try url(of: $0, vault: vault) }
				if !blockers.isEmpty {
					arguments += ["--blocked-by", blockers.joined(separator: ",")]
				}
			} catch {
				result.error = "\(error)"
				return result
			}
			arguments += issue.attachments.flatMap { ["--attach", $0.attachArgument] }

			let body = try String(contentsOf: URL(filePath: issue.bodyFile), encoding: .utf8)
			try fillPlaceholders(in: body, vault: vault)
				.write(to: directory.appending(path: Self.createBodyFileName), atomically: true, encoding: .utf8)
			let output = try await gh.run(arguments, in: directory)
			guard let created = IssueReference.last(in: output.standardOutput) else {
				let error = output.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
				result.error = error.isEmpty ? "gh issue create failed without printing an issue URL." : error
				return result
			}

			try DraftFile.markFiled(draftFile, as: created)
			filed = created
		}
		result.url = filed.url
		result.issue = filed.linkText

		var failed = try await stillStaged(issue.attachments, url: filed.url)
		if !failed.isEmpty {
			try await gh.issueBody(filed.url)
				.write(to: directory.appending(path: Self.retryBodyFileName), atomically: true, encoding: .utf8)
			_ = try await gh.run(
				["issue", "edit", filed.url, "--body-file", Self.retryBodyFileName]
					+ failed.flatMap { ["--attach", $0.attachArgument] },
				in: directory,
			)
			failed = try await stillStaged(failed, url: filed.url)
		}
		result.uploaded = issue.attachments.count - failed.count
		result.failed = failed.map(\.source)
		return result
	}

	/// Reads each issue's body back and fills in the links to drafts that were filed after it,
	/// recording an error on any issue whose body still isn't complete. Returns the complete bodies
	/// by draft.
	private func fillLinks(
		_ batch: PreparedIssueBatch,
		results: inout [CreatedIssue],
		vault: VaultFiles,
	) async throws -> [String: String] {
		var bodies: [String: String] = [:]
		for (index, issue) in batch.issues.enumerated() {
			guard let url = results[index].url else { continue }

			var body = try await gh.issueBody(url)
			if !IssuePlaceholder.drafts(in: body).isEmpty {
				let filled = try fillPlaceholders(in: body, vault: vault)
				let directory = URL(filePath: issue.stageDir, directoryHint: .isDirectory)
				try filled.write(
					to: directory.appending(path: Self.linksBodyFileName),
					atomically: true,
					encoding: .utf8,
				)
				let output = try await gh.run(
					["issue", "edit", url, "--body-file", Self.linksBodyFileName],
					in: directory,
				)
				guard output.succeeded else {
					let error = output.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
					results[index].error = "Its links to later issues couldn't be filled in. \(error)"
					continue
				}

				body = filled
			}

			let unfilled = IssuePlaceholder.drafts(in: body)
			if !unfilled.isEmpty {
				let names = unfilled.map { "`\(IssueBatch.name(of: URL(filePath: $0)))`" }
				results[index].error = "Its body still links \(Staging.list(names)), which aren't filed."
			} else if body.contains("![[") || issue.attachments.contains(where: { body.contains($0.staged) }) {
				results[index].error = "Its body on GitHub still embeds a file from the vault."
			}
			if results[index].error == nil {
				bodies[issue.draft] = body
			}
		}
		return bodies
	}

	/// `body` with each placeholder for a filed draft turned into a link to its issue.
	private func fillPlaceholders(in body: String, vault: VaultFiles) throws -> String {
		var issues: [String: IssueReference] = [:]
		for path in IssuePlaceholder.drafts(in: body) {
			let draft = try Draft.parse(String(contentsOf: vault.file(at: path), encoding: .utf8))
			issues[path] = draft.filedIssue
		}
		return IssuePlaceholder.fill(body, with: issues)
	}

	/// The URL of the issue `target` names, reading a draft's issue from its file.
	private func url(of target: IssueTarget, vault: VaultFiles) throws -> String {
		if let issue = target.issue {
			return issue
		}
		guard let path = target.draft else {
			throw RuntimeError("A `parent` or `blocked by` in the manifest names no issue.")
		}
		guard let issue = try Draft.parse(String(contentsOf: vault.file(at: path), encoding: .utf8)).filedIssue else {
			throw RuntimeError("`\(IssueBatch.name(of: URL(filePath: path)))` has to be filed first, and it isn't.")
		}

		return issue.url
	}

	/// The attachments whose staged path is still in the body of the issue at `url`, which means they
	/// didn't upload.
	private func stillStaged(_ attachments: [Attachment], url: String) async throws -> [Attachment] {
		guard !attachments.isEmpty else { return [] }

		return try await PullRequestCreator.stillStaged(attachments, in: gh.issueBody(url))
	}
}
