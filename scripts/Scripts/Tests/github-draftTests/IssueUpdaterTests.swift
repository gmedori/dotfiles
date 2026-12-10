import CustomDump
import Foundation
import Testing
@testable import github_draft

struct `updating filed issues` {
	static let url = FakeGitHubCLI.issuesURL + "40"
	static let filed = "status: submitted\nissue: '[example#40](https://github.com/gmedori/example/issues/40)'"

	let drafts: IssueDrafts
	let gh: FakeGitHubCLI
	let stage: URL

	var stageExists: Bool {
		FileManager.default.fileExists(atPath: stage.path(percentEncoded: false))
	}

	init() throws {
		self.drafts = try IssueDrafts()
		self.gh = try FakeGitHubCLI(script: FakeGitHubCLI.issueScript)
		self.stage = drafts.vault.root.appending(path: "stage", directoryHint: .isDirectory)
		try drafts.vault.write("\(IssueDrafts.folder)/assets/hallway.png")
		try gh.setIssue(40, title: "iOS: Board the Tantive", body: "Already filed.\n")
	}

	/// Rewrites the filed draft `Board the Tantive` with `body`.
	func edit(_ body: String) throws {
		try drafts.write("Board the Tantive", Self.filed, body: body)
	}

	func prepare(_ names: [String] = ["Board the Tantive"]) async throws -> PreparedIssueBatch {
		var batch = try drafts.prepare(names)
		await IssueStaging.readFiledIssues(&batch, gh: gh.cli)
		try IssueStaging.saveManifest(batch)
		return batch
	}

	func update() async throws -> UpdatedIssues {
		let batch = try #require(try IssueStaging.loadManifest(from: stage))
		return try await IssueUpdater(gh: gh.cli).update(batch, in: stage)
	}

	/// The `gh issue edit` calls.
	func edits() throws -> [[String]] {
		try gh.calls().filter { $0.starts(with: ["issue", "edit"]) }
	}

	@Test
	func `Edits the issue from the draft and brings GitHub's copy of the body back`() async throws {
		try edit("- [x] 1. Board the Tantive\n\n![[hallway.png|The Tantive's hallway]]\n")
		let batch = try await prepare()
		try #require(batch.ok, "\(batch.errors)")
		#expect(batch.issues[0].changed == true)

		let updated = try await update()

		expectNoDifference(updated, UpdatedIssues(
			issues: [
				UpdatedIssue(
					draft: drafts.path("Board the Tantive"),
					title: "iOS: Board the Tantive",
					url: Self.url,
					issue: "example#40",
					updated: true,
					uploaded: 1,
					failed: [],
				)
			],
			bodiesReplaced: true,
			trash: [drafts.vault
				.root
				.appending(path: "\(IssueDrafts.folder)/assets/hallway.png")
				.path(percentEncoded: false)],
			kept: [],
		))
		try expectNoDifference(edits(), [
			[
				"issue", "edit", Self.url, "--title", "iOS: Board the Tantive", "--body-file", "body.md",
				"--attach", "./01-hallway.png#The Tantive's hallway",
			]
		])
		try expectNoDifference(drafts.vault.read(drafts.file("Board the Tantive")), """
			---
			type: issue draft
			repo: gmedori/example
			\(Self.filed)
			---
			# iOS: Board the Tantive

			- [x] 1. Board the Tantive

			![The Tantive's hallway](https://github.com/user-attachments/assets/01-hallway.png)

			""")
		#expect(!stageExists)
	}

	@Test
	func `Leaves an issue alone when its draft doesn't change it`() async throws {
		let batch = try await prepare()
		#expect(batch.issues[0].changed == false)

		let updated = try await update()

		#expect(updated.bodiesReplaced)
		#expect(updated.issues.map(\.updated) == [false])
		#expect(try edits().isEmpty)
	}

	@Test
	func `Changes the title when only the title changed`() async throws {
		try gh.setIssue(40, title: "Board the Tantive", body: "Already filed.\n")
		let batch = try await prepare()
		#expect(batch.issues[0].currentTitle == "Board the Tantive")
		#expect(batch.issues[0].changed == true)

		let updated = try await update()

		#expect(updated.issues.map(\.updated) == [true])
		#expect(try gh.issueTitle(40) == "iOS: Board the Tantive")
	}

	@Test
	func `Doesn't undo a change made on GitHub after prepare read the issue`() async throws {
		try edit("- [x] 1. Board the Tantive\n")
		_ = try await prepare()
		try gh.setIssue(40, title: "iOS: Board the Tantive", body: "Zac added this.\n")

		let updated = try await update()

		#expect(!updated.bodiesReplaced)
		#expect(updated.issues[0].updated == false)
		#expect(updated.issues[0].error?.hasPrefix("The issue changed on GitHub after `prepare` read it") == true)
		#expect(try edits().isEmpty)
		#expect(try gh.issueBody(40) == "Zac added this.\n")
		#expect(try drafts.vault.read(drafts.file("Board the Tantive")).contains("- [x] 1. Board the Tantive"))
	}

	@Test
	func `Reports an edit that gh didn't make`() async throws {
		try edit("- [x] 1. Board the Tantive\n")
		_ = try await prepare()
		try gh.failToUpdate()

		let updated = try await update()

		#expect(!updated.bodiesReplaced)
		#expect(updated.issues[0].updated == false)
		#expect(updated.issues[0].error == "HTTP 403: Forbidden")
	}

	@Test
	func `Uploads a failed attachment again and keeps the draft when it fails twice`() async throws {
		try edit("![[hallway.png|The Tantive's hallway]]\n")
		_ = try await prepare()
		try gh.fail(["./01-hallway.png"], in: "edit")

		let updated = try await update()

		#expect(!updated.bodiesReplaced)
		#expect(updated.issues[0].updated)
		#expect(updated.issues[0].uploaded == 0)
		#expect(updated.issues[0].failed == ["\(IssueDrafts.folder)/assets/hallway.png"])
		#expect(try edits().last == [
			"issue", "edit", Self.url, "--body-file", "body-retry.md", "--attach",
			"./01-hallway.png#The Tantive's hallway",
		])
		#expect(try drafts.vault.read(drafts.file("Board the Tantive")).contains("![[hallway.png"))
		#expect(stageExists)
	}

	@Test
	func `Refuses a batch with a draft that isn't filed`() async throws {
		try edit("Then [[2026-12-09 Rescue Leia]].\n")
		let batch = try await prepare()
		try #require(batch.ok, "\(batch.errors)")

		await #expect(throws: (any Error).self) {
			try await update()
		}
		#expect(try edits().isEmpty)
	}
}
