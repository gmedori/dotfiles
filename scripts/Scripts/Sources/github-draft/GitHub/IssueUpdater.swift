import CommandKit
import Foundation

/// Updates the filed issues in a staged batch from their drafts, and brings each issue's body back
/// into its draft.
///
/// Every draft in the batch has to be filed already, and `prepare` has to have read each issue's
/// title and body from GitHub. For each issue whose draft changed it, the updater reads the issue
/// again, and leaves it alone with an error when it changed on GitHub after `prepare` read it, so an
/// edit made there isn't undone without being shown first. Otherwise it runs `gh issue edit --attach`
/// from the issue's staging folder with the draft's title and staged body. Labels, assignees, parent,
/// and blockers stay as they are on GitHub.
///
/// Uploads are checked the way `IssueCreator` checks them, with one more try through
/// `gh issue edit`. When every issue is updated with every upload in, each updated draft's body is
/// replaced with GitHub's copy, and the updater lists the attachments that no note embeds anymore.
struct IssueUpdater {
	/// The `gh` that reads and edits the issues. Tests swap in a stand-in.
	let gh: GitHubCLI

	/// Updates the issues in `batch`, staged in `stageDirectory`. Deletes the staging folder once
	/// every draft holds its issue's body.
	func update(_ batch: PreparedIssueBatch, in stageDirectory: URL) async throws -> UpdatedIssues {
		guard batch.ok else {
			throw RuntimeError(
				"`prepare` found errors in this batch, so nothing was updated. Fix the drafts and run `github-draft prepare` again."
			)
		}

		let unfiled = batch.issues.filter { $0.filed == nil }
		guard unfiled.isEmpty else {
			let names = unfiled.map { "`\(IssueBatch.name(of: URL(filePath: $0.draft)))`" }
			throw RuntimeError(
				"\(Staging.list(names)) \(unfiled.count == 1 ? "isn't" : "aren't") filed yet, so nothing was updated. "
					+ "File \(unfiled.count == 1 ? "it" : "them") with `github-draft create`, "
					+ "then run `github-draft prepare` again."
			)
		}
		guard batch.issues.allSatisfy({ $0.changed != nil }) else {
			throw RuntimeError(
				"`prepare` didn't read these issues from GitHub, so there's nothing to compare the drafts with. "
					+ "Run `github-draft prepare` again."
			)
		}

		let vault = VaultFiles(root: URL(filePath: batch.vault, directoryHint: .isDirectory))
		var results: [UpdatedIssue] = []
		var bodies: [String: String] = [:]
		for issue in batch.issues {
			let (result, body) = try await update(issue, vault: vault)
			results.append(result)
			bodies[issue.draft] = body
		}
		guard results.allSatisfy({ $0.failed.isEmpty && $0.error == nil }) else {
			return UpdatedIssues(issues: results, bodiesReplaced: false, trash: [], kept: [])
		}

		for (draft, body) in bodies {
			try DraftFile.replaceBody(vault.file(at: draft), with: body)
		}
		let (trash, kept) = vault.trashAndKept(Set(batch.issues.flatMap { $0.attachments.map(\.source) }).sorted())
		// Ignoring the error here leaves the staging folder in the system temp folder, which macOS
		// clears on its own, and every issue is already updated.
		try? FileManager.default.removeItem(at: stageDirectory)
		return UpdatedIssues(issues: results, bodiesReplaced: true, trash: trash, kept: kept)
	}
}

// MARK: - Static Members

extension IssueUpdater {
	/// The file in an issue's staging folder that holds the body for a retry.
	static let retryBodyFileName = "body-retry.md"
}

// MARK: - Private Helpers

extension IssueUpdater {
	/// Updates `issue` when its draft changed it, and checks its uploads. Returns the issue's body on
	/// GitHub when the draft should get it, which is when `gh` edited the issue with every upload in.
	private func update(
		_ issue: PreparedIssue,
		vault: VaultFiles,
	) async throws -> (result: UpdatedIssue, body: String?) {
		let url = issue.filed ?? ""
		var result = UpdatedIssue(
			draft: issue.draft,
			title: issue.title,
			url: url,
			issue: IssueReference.parse(url)?.linkText ?? url,
			updated: false,
			uploaded: 0,
			failed: [],
		)

		let draft = try Draft.parse(String(contentsOf: vault.file(at: issue.draft), encoding: .utf8))
		guard draft.filedIssue?.url == url else {
			result.error = "The draft's `issue` doesn't link \(result.issue) anymore. Run `github-draft prepare` again."
			return (result, nil)
		}
		guard issue.changed == true else { return (result, nil) }

		result.failed = issue.attachments.map(\.source)
		guard let title = issue.title, let currentBodyFile = issue.currentBodyFile else {
			result.error = "The draft has no title. Fix it and run `github-draft prepare` again."
			return (result, nil)
		}

		do {
			let currentBody = try String(contentsOf: URL(filePath: currentBodyFile), encoding: .utf8)
			let bodyOnGitHub = try await gh.issueBody(url)
			let titleOnGitHub = try await gh.issueTitle(url)
			guard
				titleOnGitHub == issue.currentTitle,
				DraftFile.cleanedBody(bodyOnGitHub) == DraftFile.cleanedBody(currentBody)
			else {
				result.error = "The issue changed on GitHub after `prepare` read it, so it wasn't updated. "
					+ "Run `github-draft prepare` again to see the change."
				return (result, nil)
			}

			let directory = URL(filePath: issue.stageDir, directoryHint: .isDirectory)
			let output = try await gh.run(
				["issue", "edit", url, "--title", title, "--body-file", Staging.bodyFileName]
					+ issue.attachments.flatMap { ["--attach", $0.attachArgument] },
				in: directory,
			)
			var body = try await gh.issueBody(url)
			// `gh issue edit` exits 1 when an upload fails but still edits the issue, so an unchanged body
			// is what tells an edit that didn't happen apart from one with a failed upload.
			guard output.succeeded || DraftFile.cleanedBody(body) != DraftFile.cleanedBody(currentBody) else {
				let error = output.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
				result.error = error.isEmpty ? "gh issue edit failed without saying why." : error
				return (result, nil)
			}

			result.updated = true
			var failed = PullRequestCreator.stillStaged(issue.attachments, in: body)
			if !failed.isEmpty {
				try body.write(to: directory.appending(path: Self.retryBodyFileName), atomically: true, encoding: .utf8)
				_ = try await gh.run(
					["issue", "edit", url, "--body-file", Self.retryBodyFileName]
						+ failed.flatMap { ["--attach", $0.attachArgument] },
					in: directory,
				)
				body = try await gh.issueBody(url)
				failed = PullRequestCreator.stillStaged(failed, in: body)
			}
			result.uploaded = issue.attachments.count - failed.count
			result.failed = failed.map(\.source)
			return (result, failed.isEmpty ? body : nil)
		} catch {
			result.error = "\(error)"
			return (result, nil)
		}
	}
}
