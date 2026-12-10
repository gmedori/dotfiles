import Foundation

/// The issue drafts that `prepare` files together, in the order they're filed.
///
/// The batch starts with the drafts `prepare` is given and adds every unfiled issue draft they link
/// to, through `parent`, `blocked by`, or a wiki link in the body, and every unfiled draft those link
/// to. A filed draft's link already points at its issue, so the batch doesn't follow it.
///
/// Parents and blockers are filed before the issues that name them, so `create` can pass their
/// URLs to `gh`. Links in the body don't decide the order, since `create` fills in a link to an issue
/// filed later with a second pass.
struct IssueBatch {
	/// The drafts in filing order.
	var members: [Member]
	/// A sentence for each problem that stops the batch from being filed, each naming its draft.
	var errors: [String]
	/// A sentence for each thing to know before filing that doesn't stop it.
	var warnings: [String]

	/// Collects the batch that starts with `named`, the issue drafts `prepare` was given.
	init(named: [URL], in vault: VaultFiles) {
		var collector = Collector(vault: vault, named: Set(named))
		collector.collect(named)
		let (order, cycles) = Self.filingOrder(collector.members)
		self.members = order.map { collector.members[$0] }
		self.errors = collector.errors + cycles
		self.warnings = collector.warnings
	}
}

// MARK: - Supporting Types

extension IssueBatch {
	/// One draft in the batch.
	struct Member {
		/// The draft's file.
		var file: URL
		/// The draft as it was read.
		var draft: Draft
		/// Whether `prepare` was given this draft, instead of adding it because another draft links it.
		var wasNamed: Bool
		/// The issue this one is a sub-issue of.
		var parent: Reference? = nil
		/// The issues that block this one.
		var blockedBy: [Reference] = []

		/// The draft's file name without `.md`, which every message about it uses.
		var name: String {
			IssueBatch.name(of: file)
		}
	}

	/// An issue that `parent` or `blocked by` names.
	enum Reference: Equatable {
		/// An issue draft in the batch, which is filed first.
		case draft(URL)
		/// An issue already on GitHub.
		case issue(IssueReference)
	}

	/// Reads each draft once and follows its links to the drafts it adds.
	private struct Collector {
		let vault: VaultFiles
		let named: Set<URL>
		var members: [Member] = []
		var errors: [String] = []
		var warnings: [String] = []

		mutating func collect(_ start: [URL]) {
			var queue = start
			var seen: Set<URL> = []
			var index = 0
			while index < queue.count {
				let file = queue[index]
				index += 1
				guard !seen.contains(file) else { continue }

				seen.insert(file)
				if let member = read(file) {
					members.append(member)
					queue += links(of: member)
				}
			}
		}

		/// Reads the draft at `file` and checks it, or records why it can't be filed and returns `nil`.
		private mutating func read(_ file: URL) -> Member? {
			let name = IssueBatch.name(of: file)
			let draft: Draft
			do {
				draft = try Draft.parse(String(contentsOf: file, encoding: .utf8))
			} catch {
				errors.append("`\(name)`: \(error)")
				return nil
			}
			guard draft.kind == .issue else {
				errors.append("`\(name)` isn't an issue draft, since its `type` isn't `issue draft`.")
				return nil
			}

			var member = Member(file: file, draft: draft, wasNamed: named.contains(file))
			if let issue = draft.filedIssue {
				warnings.append(
					"`\(name)` is already filed as \(issue.linkText). `update` updates it from the draft, "
						+ "and `create` won't file a batch that has it."
				)
				return member
			}
			if draft.issue != nil {
				errors.append("`\(name)` has an `issue` property that isn't a link to an issue on GitHub.")
			}

			let missing = draft.missingProperties
			if !missing.isEmpty {
				errors.append("`\(name)`: The frontmatter is missing \(Staging.list(missing.map { "`\($0)`" })).")
			}
			if draft.title == nil {
				errors.append("`\(name)`: The draft has no title line starting with `# `.")
			}
			errors += draft.propertyErrors.map { "`\(name)`: \($0)" }
			member.parent = draft.parent.flatMap { reference($0, property: "parent", in: member) }
			member.blockedBy = draft.blockedBy.compactMap { reference($0, property: "blocked by", in: member) }
			return member
		}

		/// The unfiled drafts that `member` links to, through its frontmatter and its body.
		private func links(of member: Member) -> [URL] {
			var files: [URL] = []
			for case let .draft(file) in [member.parent].compactMap(\.self) + member.blockedBy {
				files.append(file)
			}
			let rewriter = BodyRewriter(noteDirectory: member.file.deletingLastPathComponent(), vault: vault)
			files += rewriter.rewrite(member.draft.bodyLines, startLine: member.draft.bodyStartLine).linkedDrafts
			return files
		}

		/// The issue that `value`, from `property` in `member`'s frontmatter, points at, or `nil` with
		/// an error recorded when it doesn't point at one.
		private mutating func reference(_ value: String, property: String, in member: Member) -> Reference? {
			if let link = value.wholeMatch(of: /\[\[([^\]|]*)(?:\|[^\]]*)?\]\]/) {
				let links = DraftLinks(vault: vault, noteDirectory: member.file.deletingLastPathComponent())
				switch links.target(of: String(link.output.1)) {
					case let .filed(issue):
						return .issue(issue)
					case let .unfiled(file):
						return .draft(file)
					case let .invalid(reason):
						errors.append("`\(member.name)`: `\(property)` links `\(value)`, \(reason).")
						return nil
				}
			}
			if let issue = IssueReference.parse(value) {
				return .issue(issue)
			}

			errors.append(
				"`\(member.name)`: `\(property)` is `\(value)`, "
					+ "which isn't a wiki link to an issue draft or a link to an issue on GitHub."
			)
			return nil
		}
	}

	/// A depth-first search that puts each draft after the drafts it names.
	private struct OrderSearch {
		let edges: [[Int]]
		var order: [Int] = []
		var cycles: [[Int]] = []
		var stack: [Int] = []
		var done: Set<Int> = []

		mutating func visit(_ index: Int) {
			guard !done.contains(index) else { return }

			if let start = stack.firstIndex(of: index) {
				cycles.append(Array(stack[start...]) + [index])
				return
			}
			stack.append(index)
			for next in edges[index] {
				visit(next)
			}
			stack.removeLast()
			done.insert(index)
			order.append(index)
		}
	}
}

// MARK: - Static Members

extension IssueBatch {
	/// The file name of `file` without `.md`.
	static func name(of file: URL) -> String {
		file.deletingPathExtension().lastPathComponent
	}

	/// The indexes of `members` in filing order, with every draft after the drafts its `parent` and
	/// `blocked by` name, and a sentence for each cycle among them. Drafts keep the order they were
	/// found in wherever their links allow it. An edge that closes a cycle is left out of the order.
	static func filingOrder(_ members: [Member]) -> (order: [Int], cycles: [String]) {
		var indexes: [URL: Int] = [:]
		for (index, member) in members.enumerated() {
			indexes[member.file] = index
		}
		let edges = members.map { member in
			([member.parent].compactMap(\.self) + member.blockedBy).compactMap { reference -> Int? in
				guard case let .draft(file) = reference else { return nil }

				return indexes[file]
			}
		}

		var search = OrderSearch(edges: edges)
		for index in members.indices {
			search.visit(index)
		}
		let cycles = search.cycles.map { cycle in
			let names = cycle.map { "`\(members[$0].name)`" }.joined(separator: " → ")
			return "\(names) form a cycle through `parent` and `blocked by`, so none of them can be filed first."
		}
		return (search.order, cycles)
	}
}
