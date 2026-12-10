import CommandKit
import CustomDump
import Foundation
import Testing
@testable import github_draft

struct `filing a batch of issues` {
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
	}

	func create() async throws -> CreatedIssues {
		let batch = try #require(try IssueStaging.loadManifest(from: stage))
		return try await IssueCreator(gh: gh.cli).create(batch, in: stage)
	}

	func prepare() throws {
		let batch = try drafts.prepare(["Rescue Leia"])
		try #require(batch.ok, "\(batch.errors)")
		try IssueStaging.saveManifest(batch)
	}

	/// The `gh issue create` calls, without `--help`.
	func creations() throws -> [[String]] {
		try gh.calls().filter { $0.starts(with: ["issue", "create"]) && !$0.contains("--help") }
	}

	@Test
	func `Files parents and blockers first and passes each issue's relationships`() async throws {
		try prepare()
		let created = try await create()

		#expect(created.bodiesReplaced)
		#expect(created.issues.map(\.url) == [1, 2, 3].map { FakeGitHubCLI.issuesURL + "\($0)" })
		#expect(created.issues.map(\.issue) == ["example#1", "example#2", "example#3"])
		#expect(created.issues.allSatisfy { $0.error == nil && $0.failed.isEmpty && !$0.alreadyFiled })
		try expectNoDifference(creations(), [
			[
				"issue", "create", "-R", "gmedori/example", "--title", "iOS: Deliver the plans",
				"--body-file", "body-create.md", "--label", "iOS", "--assignee", "gmedori",
				"--attach", "./01-plans.png#The Death Star plans",
			],
			[
				"issue", "create", "-R", "gmedori/example", "--title", "iOS: Find R2-D2",
				"--body-file", "body-create.md",
				"--parent", FakeGitHubCLI.issuesURL + "1",
				"--blocked-by", "https://github.com/gmedori/example/issues/40",
				"--attach", "./02-droid.png",
			],
			[
				"issue", "create", "-R", "gmedori/example", "--title", "iOS: Rescue Leia",
				"--body-file", "body-create.md",
				"--parent", FakeGitHubCLI.issuesURL + "1",
				"--blocked-by", FakeGitHubCLI.issuesURL + "2",
				"--attach", "./03-hologram.mov",
			],
		])
		let directories = try gh.workingDirectories()
		#expect(URL(filePath: directories[0]).lastPathComponent == "01-2026-12-09-deliver-the-plans")
		#expect(!stageExists)
	}

	@Test
	func `Fills in links to earlier issues before filing and to later ones in a second pass`() async throws {
		try prepare()
		_ = try await create()

		let edits = try gh.calls().filter { $0.starts(with: ["issue", "edit"]) }
		#expect(edits == [["issue", "edit", FakeGitHubCLI.issuesURL + "1", "--body-file", "body-links.md"]])
		try expectNoDifference(gh.issueBody(1), """
			Tracks getting the plans to the Rebellion.

			- [Rescue the princess](https://github.com/gmedori/example/issues/3)

			![The Death Star plans](https://github.com/user-attachments/assets/01-plans.png)

			""")
		try expectNoDifference(
			gh.issueBody(2),
			"""
			The plans are in [example#1](https://github.com/gmedori/example/issues/1).

			![](https://github.com/user-attachments/assets/02-droid.png)

			""",
		)
	}

	@Test
	func `Marks each draft filed and replaces its body with GitHub's copy`() async throws {
		try prepare()
		_ = try await create()

		try expectNoDifference(drafts.vault.read(drafts.file("Deliver the plans")), """
			---
			type: issue draft
			status: submitted
			issue: '[example#1](https://github.com/gmedori/example/issues/1)'
			repo: gmedori/example
			labels:
			  - iOS
			assignees:
			  - gmedori
			---
			# iOS: Deliver the plans

			Tracks getting the plans to the Rebellion.

			- [Rescue the princess](https://github.com/gmedori/example/issues/3)

			![The Death Star plans](https://github.com/user-attachments/assets/01-plans.png)

			""")
		#expect(try Draft.parse(drafts.vault.read(drafts.file("Rescue Leia"))).filedIssue?.number == 3)
	}

	@Test
	func `Lists the attachments no other note embeds for the Trash`() async throws {
		try prepare()
		let created = try await create()

		let root = drafts.vault.root
		#expect(created.trash.map { URL(filePath: $0).normalizedPath } == [
			root.appending(path: "\(IssueDrafts.folder)/assets/hologram.mov").normalizedPath,
			root.appending(path: "\(IssueDrafts.folder)/assets/plans.png").normalizedPath,
		])
		#expect(created.kept.map { URL(filePath: $0).normalizedPath } == [
			root.appending(path: "\(IssueDrafts.folder)/assets/droid.png").normalizedPath
		])
	}

	@Test
	func `Files only the rest of the batch when run again after an issue didn't open`() async throws {
		try prepare()
		try gh.failToOpen(titles: ["iOS: Rescue Leia"])

		let first = try await create()

		#expect(!first.bodiesReplaced)
		#expect(first.issues.map(\.url) == [FakeGitHubCLI.issuesURL + "1", FakeGitHubCLI.issuesURL + "2", nil])
		#expect(first.issues[2].error == "could not create issue")
		#expect(first.trash.isEmpty)
		#expect(try Draft.parse(drafts.vault.read(drafts.file("Find R2-D2"))).filedIssue?.number == 2)
		#expect(try Draft.parse(drafts.vault.read(drafts.file("Rescue Leia"))).filedIssue == nil)
		#expect(try drafts.vault.read(drafts.file("Deliver the plans")).contains("![[plans.png|The Death Star plans]]"))
		#expect(stageExists)

		try gh.failToOpen(titles: [])
		let second = try await create()

		#expect(second.bodiesReplaced)
		#expect(second.issues.map(\.alreadyFiled) == [true, true, false])
		#expect(second.issues.map(\.url) == [1, 2, 3].map { FakeGitHubCLI.issuesURL + "\($0)" })
		#expect(try creations().map { $0[5] } == [
			"iOS: Deliver the plans",
			"iOS: Find R2-D2",
			"iOS: Rescue Leia",
			"iOS: Rescue Leia",
		])
		#expect(try gh.issueBody(1).contains("[Rescue the princess](https://github.com/gmedori/example/issues/3)"))
	}

	@Test
	func `Stops after an issue that doesn't open and files nothing after it`() async throws {
		try prepare()
		try gh.failToOpen(titles: ["iOS: Find R2-D2"])

		let created = try await create()

		#expect(created.issues.map(\.url) == [FakeGitHubCLI.issuesURL + "1", nil, nil])
		#expect(created.issues[2].error == "It wasn't filed, because an issue before it in the batch didn't open.")
		#expect(try creations().count == 2)
	}

	@Test
	func `Uploads failed attachments again and keeps the drafts when an upload fails twice`() async throws {
		try prepare()
		try gh.fail(["./02-droid.png"], in: "create")
		try gh.fail(["./02-droid.png"], in: "edit")

		let created = try await create()

		#expect(!created.bodiesReplaced)
		#expect(created.issues[1].failed == ["\(IssueDrafts.folder)/assets/droid.png"])
		#expect(created.issues[1].uploaded == 0)
		#expect(try gh.calls().contains([
			"issue", "edit", FakeGitHubCLI.issuesURL + "2", "--body-file", "body-retry.md", "--attach",
			"./02-droid.png",
		]))
		#expect(try drafts.vault.read(drafts.file("Find R2-D2")).contains("![[droid.png]]"))
		#expect(stageExists)
	}

	@Test
	func `Refuses a batch with a draft that was already filed and points to update`() async throws {
		let batch = try drafts.prepare(["Rescue Leia", "Board the Tantive"])
		try #require(batch.ok, "\(batch.errors)")

		let error = await #expect(throws: RuntimeError.self) {
			try await IssueCreator(gh: gh.cli).create(batch, in: stage)
		}
		#expect(error?.description == "`2026-12-09 Board the Tantive` is already on GitHub, so nothing was filed. "
			+ "Update filed issues with `github-draft update`, and file the rest in a batch without them.")
		#expect(try gh.calls().isEmpty)
		#expect(try Draft.parse(drafts.vault.read(drafts.file("Rescue Leia"))).filedIssue == nil)
	}

	@Test
	func `Refuses a batch that prepare found errors in`() async throws {
		var batch = try drafts.prepare(["Rescue Leia"])
		batch.ok = false

		await #expect(throws: (any Error).self) {
			try await IssueCreator(gh: gh.cli).create(batch, in: stage)
		}
		#expect(try gh.calls().isEmpty)
	}
}
