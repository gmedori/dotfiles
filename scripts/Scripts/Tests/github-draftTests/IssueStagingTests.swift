import Foundation
import Testing
@testable import github_draft

/// Issue drafts about the Death Star plans, in a throwaway vault.
///
/// `Deliver the plans` is the parent of `Find R2-D2` and `Rescue Leia`, and links to `Rescue Leia`
/// in its body. `Rescue Leia` is blocked by `Find R2-D2`, which is blocked by `Board the Tantive`,
/// an issue that's already filed.
struct IssueDrafts {
	static let folder = "Teleport/GitHub Drafts"

	let vault: TemporaryVault

	init() throws {
		self.vault = try TemporaryVault()
		try vault.write("\(Self.folder)/assets/plans.png")
		try vault.write("\(Self.folder)/assets/hologram.mov")
		try vault.write("\(Self.folder)/assets/droid.png")
		try vault.write("Quests/Steal the plans.md", "Watching ![[droid.png]] here.\n")
		try write(
			"Deliver the plans",
			"""
			labels:
			  - iOS
			assignees:
			  - gmedori
			""",
			body: """
				Tracks getting the plans to the Rebellion.

				- [[2026-12-09 Rescue Leia|Rescue the princess]]

				![[plans.png|The Death Star plans]]
				""",
		)
		try write(
			"Find R2-D2",
			"""
			parent: "[[2026-12-09 Deliver the plans]]"
			blocked by:
			  - "[[2026-12-09 Board the Tantive]]"
			""",
			body: "The plans are in [[2026-12-09 Deliver the plans]].\n\n![[droid.png]]\n",
		)
		try write(
			"Rescue Leia",
			"""
			parent: "[[2026-12-09 Deliver the plans]]"
			blocked by:
			  - "[[2026-12-09 Find R2-D2]]"
			""",
			body: "**Help me, Obi-Wan**\n![[hologram.mov]]\n",
		)
		try write(
			"Board the Tantive",
			"""
			status: submitted
			issue: '[example#40](https://github.com/gmedori/example/issues/40)'
			""",
			body: "Already filed.\n",
		)
	}

	/// The draft named `name`, after its date.
	func file(_ name: String) -> URL {
		vault.root.appending(path: "\(Self.folder)/2026-12-09 \(name).md")
	}

	/// The draft's path from the vault root.
	func path(_ name: String) -> String {
		"\(Self.folder)/2026-12-09 \(name).md"
	}

	/// Writes an issue draft titled `iOS: <name>` with these extra frontmatter lines and body.
	@discardableResult
	func write(_ name: String, _ properties: String = "", body: String) throws -> URL {
		let status = properties.contains("status:") ? "" : "status: draft\n"
		let properties = properties.isEmpty ? "" : properties + "\n"
		return try vault.write(
			path(name),
			"---\ntype: issue draft\n\(status)repo: gmedori/example\n\(properties)---\n# iOS: \(name)\n\n\(body)",
		)
	}

	func prepare(_ names: [String], alt: [Int: String] = [:]) throws -> PreparedIssueBatch {
		try IssueStaging.prepare(
			drafts: names.map(file),
			altOverrides: alt,
			stageDirectory: vault.root.appending(path: "stage", directoryHint: .isDirectory),
		)
	}
}

struct `collecting a batch of issue drafts` {
	let drafts: IssueDrafts

	init() throws {
		self.drafts = try IssueDrafts()
	}

	@Test
	func `Adds the unfiled drafts the named ones link to, and files parents and blockers first`() throws {
		let batch = try drafts.prepare(["Rescue Leia"])

		#expect(batch.ok, "\(batch.errors)")
		#expect(batch.issues.map(\.title) == ["iOS: Deliver the plans", "iOS: Find R2-D2", "iOS: Rescue Leia"])
		#expect(batch.issues.map(\.number) == [1, 2, 3])
		#expect(batch.added == [drafts.path("Deliver the plans"), drafts.path("Find R2-D2")])
		#expect(batch.issues[1].parent == IssueTarget(draft: drafts.path("Deliver the plans")))
		#expect(batch.issues[1].blockedBy == [IssueTarget(issue: "https://github.com/gmedori/example/issues/40")])
		#expect(batch.issues[2].blockedBy == [IssueTarget(draft: drafts.path("Find R2-D2"))])
		#expect(batch.issues[0].labels == ["iOS"])
		#expect(batch.issues[0].assignees == ["gmedori"])
	}

	@Test
	func `Follows links in the body as well as the frontmatter`() throws {
		let batch = try drafts.prepare(["Deliver the plans"])

		#expect(batch.ok, "\(batch.errors)")
		#expect(batch.issues.map(\.title) == ["iOS: Deliver the plans", "iOS: Find R2-D2", "iOS: Rescue Leia"])
		#expect(batch.added == [drafts.path("Find R2-D2"), drafts.path("Rescue Leia")])
	}

	@Test
	func `Rewrites links to filed drafts as links to their issues, and links in the batch as placeholders`() throws {
		let batch = try drafts.prepare(["Rescue Leia"])
		let parent = try String(contentsOf: URL(filePath: batch.issues[0].bodyFile), encoding: .utf8)
		let blocker = try String(contentsOf: URL(filePath: batch.issues[1].bodyFile), encoding: .utf8)

		#expect(parent == """
			Tracks getting the plans to the Rebellion.

			- \(IssuePlaceholder.link(to: drafts.path("Rescue Leia"), display: "Rescue the princess"))

			![The Death Star plans](./01-plans.png)

			""")
		#expect(blocker
			.hasPrefix(
				"The plans are in \(IssuePlaceholder.link(to: drafts.path("Deliver the plans"), display: nil))."
			))
	}

	@Test
	func `Numbers attachments across the batch and stages each issue in its own folder`() throws {
		let batch = try drafts.prepare(["Rescue Leia"], alt: [2: "R2-D2 in the hangar"])

		#expect(batch.issues.map { $0.attachments.map(\.staged) } == [
			["./01-plans.png"],
			["./02-droid.png"],
			["./03-hologram.mov"],
		])
		#expect(batch.issues[1].attachments[0].alt == "R2-D2 in the hangar")
		#expect(batch.needsAlt.isEmpty)
		#expect(batch.issues.map { URL(filePath: $0.stageDir).lastPathComponent } == [
			"01-2026-12-09-deliver-the-plans",
			"02-2026-12-09-find-r2-d2",
			"03-2026-12-09-rescue-leia",
		])
		for issue in batch.issues {
			for attachment in issue.attachments {
				let copy = URL(filePath: issue.stageDir).appending(path: String(attachment.staged.dropFirst(2)))
				#expect(try drafts.vault.read(copy) == attachment.source)
			}
		}
	}

	@Test
	func `Reports a cycle through parent and blocked by`() throws {
		try drafts.write(
			"Find R2-D2",
			"""
			blocked by:
			  - "[[2026-12-09 Rescue Leia]]"
			""",
			body: "Beep.\n",
		)

		let batch = try drafts.prepare(["Rescue Leia"])

		#expect(!batch.ok)
		#expect(batch.errors == [
			"`2026-12-09 Rescue Leia` → `2026-12-09 Find R2-D2` → `2026-12-09 Rescue Leia` form a cycle "
				+ "through `parent` and `blocked by`, so none of them can be filed first."
		])
	}

	@Test
	func `Allows a cycle of links in the body, which the second pass fills in`() throws {
		try drafts.write("Find R2-D2", body: "Then [[2026-12-09 Rescue Leia]].\n")
		try drafts.write("Rescue Leia", body: "First [[2026-12-09 Find R2-D2]].\n")

		let batch = try drafts.prepare(["Rescue Leia"])

		#expect(batch.ok, "\(batch.errors)")
		#expect(batch.issues.map(\.title) == ["iOS: Rescue Leia", "iOS: Find R2-D2"])
	}

	@Test
	func `Reports links that can't point at an issue`() throws {
		try drafts.vault.write("Quests/Destroy the Death Star.md", "A quest.\n")
		try drafts.write(
			"Rescue Leia",
			"""
			parent: "[[2026-12-09 Detention Block AA-23]]"
			blocked by:
			  - "https://github.com/gmedori/example/pull/5"
			""",
			body: "See [[Destroy the Death Star]] and [[#Plan]], but not `[[In code]]`.\n",
		)

		let batch = try drafts.prepare(["Rescue Leia"])

		#expect(batch.errors == [
			"`2026-12-09 Rescue Leia`: `parent` links `[[2026-12-09 Detention Block AA-23]]`, "
				+ "but no note in the vault matches it.",
			"`2026-12-09 Rescue Leia`: `blocked by` is `https://github.com/gmedori/example/pull/5`, "
				+ "which isn't a wiki link to an issue draft or a link to an issue on GitHub.",
			"`2026-12-09 Rescue Leia`: Line 11 links `[[Destroy the Death Star]]`, "
				+ "which isn't an issue draft, and GitHub can't open other notes in the vault.",
			"`2026-12-09 Rescue Leia`: Line 11 links `[[#Plan]]`, "
				+ "which points at a heading in the draft itself, and GitHub can't open it.",
		])
	}

	@Test
	func `Reports missing frontmatter and a missing title`() throws {
		try drafts.vault.write(drafts.path("Rescue Leia"), "---\ntype: issue draft\n---\nNo title.\n")

		let batch = try drafts.prepare(["Rescue Leia"])

		#expect(batch.errors == [
			"`2026-12-09 Rescue Leia`: The frontmatter is missing `repo`.",
			"`2026-12-09 Rescue Leia`: The draft has no title line starting with `# `.",
		])
	}

	@Test
	func `Keeps a named draft that's already filed, with a warning`() throws {
		let batch = try drafts.prepare(["Board the Tantive"])

		#expect(batch.ok, "\(batch.errors)")
		#expect(batch.issues.map(\.filed) == ["https://github.com/gmedori/example/issues/40"])
		#expect(batch.warnings == [
			"`2026-12-09 Board the Tantive` is already filed as example#40. "
				+ "`update` updates it from the draft, and `create` won't file a batch that has it."
		])
	}

	@Test
	func `Reads a filed draft's issue from GitHub and saves its body beside the staged one`() async throws {
		let gh = try FakeGitHubCLI(script: FakeGitHubCLI.issueScript)
		try gh.setIssue(40, title: "iOS: Board the Tantive", body: "Already filed.\r\n")
		var batch = try drafts.prepare(["Board the Tantive", "Rescue Leia"])
		await IssueStaging.readFiledIssues(&batch, gh: gh.cli)

		#expect(batch.ok, "\(batch.errors)")
		let filed = try #require(batch.issues.first { $0.filed != nil })
		#expect(filed.currentTitle == "iOS: Board the Tantive")
		#expect(filed.changed == false)
		let currentBodyFile = try #require(filed.currentBodyFile)
		#expect(URL(filePath: currentBodyFile).deletingLastPathComponent().normalizedPath
			== URL(filePath: filed.bodyFile).deletingLastPathComponent().normalizedPath)
		#expect(try drafts.vault.read(URL(filePath: currentBodyFile)) == "Already filed.\r\n")
		#expect(batch.issues.filter { $0.filed == nil }.allSatisfy { $0.changed == nil && $0.currentBodyFile == nil })

		try gh.setIssue(40, title: "iOS: Board the Tantive", body: "Zac added this.\n")
		batch = try drafts.prepare(["Board the Tantive"])
		await IssueStaging.readFiledIssues(&batch, gh: gh.cli)
		#expect(batch.issues[0].changed == true)
	}

	@Test
	func `Reports a filed draft whose issue can't be read`() async throws {
		let gh = try FakeGitHubCLI(script: FakeGitHubCLI.issueScript)
		var batch = try drafts.prepare(["Board the Tantive"])
		await IssueStaging.readFiledIssues(&batch, gh: gh.cli)

		#expect(!batch.ok)
		#expect(batch.errors.count == 1)
		#expect(batch.errors[0].hasPrefix("`2026-12-09 Board the Tantive`: Its issue on GitHub couldn't be read."))
	}

	@Test
	func `Checks each issue's labels against its repo's labels`() async throws {
		let gh = try FakeGitHubCLI(script: FakeGitHubCLI.issueScript)
		var batch = try drafts.prepare(["Deliver the plans"])
		await IssueStaging.checkLabels(&batch, gh: gh.cli)

		#expect(batch.ok, "\(batch.errors)")
		#expect(batch.warnings.count == 1)
		#expect(batch.warnings[0]
			.hasPrefix("The labels in `gmedori/example` couldn't be read, so they weren't checked."))

		try gh.setLabels(["ios", "bug"])
		batch = try drafts.prepare(["Deliver the plans"])
		await IssueStaging.checkLabels(&batch, gh: gh.cli)
		#expect(batch.ok, "\(batch.errors)")

		try gh.setLabels(["bug"])
		batch = try drafts.prepare(["Deliver the plans"])
		await IssueStaging.checkLabels(&batch, gh: gh.cli)
		#expect(batch.errors == ["`2026-12-09 Deliver the plans`: `gmedori/example` has no `iOS` label."])
		#expect(try gh.calls().last == [
			"label", "list", "-R", "gmedori/example", "--limit", "1000", "--json", "name", "-q", ".[].name",
		])
	}

	@Test
	func `Lets a PR draft link only to filed issue drafts`() throws {
		let draftFile = try drafts.vault.write("\(IssueDrafts.folder)/2026-12-09 ios-plans.md", """
			---
			type: pr draft
			repo: gmedori/example
			branch: ios/plans
			base: main
			---
			# iOS: Plans

			Closes [[2026-12-09 Board the Tantive]].

			Part of [[2026-12-09 Rescue Leia|the rescue]].
			""")

		let prepared = try Staging.prepare(
			draft: draftFile,
			altOverrides: [:],
			stageDirectory: drafts.vault.root.appending(path: "stage", directoryHint: .isDirectory),
		)
		let body = try drafts.vault.read(URL(filePath: prepared.bodyFile))

		#expect(prepared.errors == [
			"Line 11 links `[[2026-12-09 Rescue Leia|the rescue]]`, an issue draft that isn't filed yet. "
				+ "File it with submit-issue first."
		])
		#expect(body == """
			Closes [example#40](https://github.com/gmedori/example/issues/40).

			Part of [[2026-12-09 Rescue Leia|the rescue]].

			""")
	}
}
