import CommandKit
import Foundation
import Yams

/// A PR draft or an issue draft from the vault, as the pr-description and issue-description skills
/// write them.
///
/// The frontmatter's `type` says which kind of draft it is. A PR draft holds `repo`, `branch`, and
/// `base`, and an issue draft holds `repo` and, optionally, `labels`, `assignees`, `parent`, and
/// `blocked by`. The first line that starts with `# ` is the title, and the lines after it are the
/// body.
struct Draft: Equatable, Sendable {
	/// The `type` property's text, or `nil` when the draft has none.
	var type: String? = nil
	/// The GitHub repository, as `owner/name`.
	var repo: String? = nil
	/// The branch with a pull request's changes, slashes included.
	var branch: String? = nil
	/// The branch a pull request merges into.
	var base: String? = nil
	/// The `issue` property's text, which a filed issue draft holds as a link to its issue.
	var issue: String? = nil
	/// The labels an issue gets.
	var labels: [String] = []
	/// The GitHub logins an issue is assigned to.
	var assignees: [String] = []
	/// The `parent` property's text, a link to the issue this one is a sub-issue of.
	var parent: String? = nil
	/// The `blocked by` property's values, links to the issues that block this one.
	var blockedBy: [String] = []
	/// A sentence for each property whose value has the wrong shape, like a list where one link
	/// belongs.
	var propertyErrors: [String] = []
	/// The title line's text without the `# `, or `nil` when the draft has no title line.
	var title: String? = nil
	/// The lines after the title line, or every line after the frontmatter when there's no title.
	var bodyLines: [String]
	/// The 1-based line number in the file of the first line in `bodyLines`.
	var bodyStartLine: Int

	/// The kind of draft that `type` names, or `nil` when it names neither kind.
	var kind: Kind? {
		type.flatMap(Kind.init)
	}

	/// The issue that a filed issue draft's `issue` property links to.
	var filedIssue: IssueReference? {
		issue.flatMap(IssueReference.parse)
	}

	/// The frontmatter properties the draft's kind needs that the draft doesn't have, in the order
	/// they're listed in the draft format. A draft with no kind is checked as a PR draft.
	var missingProperties: [String] {
		let required = kind == .issue ? [("repo", repo)] : [("repo", repo), ("branch", branch), ("base", base)]
		return required.filter { $0.1 == nil }.map(\.0)
	}
}

// MARK: - Supporting Types

extension Draft {
	/// The kinds of draft, by the `type` value that marks each.
	enum Kind: String, Codable, Sendable {
		/// A pull request's description, from pr-description.
		case pullRequest = "pr draft"
		/// An issue, from issue-description.
		case issue = "issue draft"
	}
}

// MARK: - Static Members

extension Draft {
	/// What a draft's title line starts with.
	static let titlePrefix = "# "

	/// Reads a draft's frontmatter, title, and body. Throws when the frontmatter never closes or
	/// isn't a list of properties.
	static func parse(_ text: String) throws -> Draft {
		var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
		var properties = Yams.Node.Mapping([])
		var frontmatterLineCount = 0

		if lines.first.map(isDelimiter) == true {
			guard let closing = lines.dropFirst().firstIndex(where: isDelimiter) else {
				throw RuntimeError("The draft's frontmatter never closes with `---`.")
			}

			properties = try parseProperties(lines[1 ..< closing].joined(separator: "\n"))
			frontmatterLineCount = closing + 1
		}
		lines.removeFirst(frontmatterLineCount)

		var draft = Draft(
			type: value("type", in: properties),
			repo: value("repo", in: properties),
			branch: value("branch", in: properties),
			base: value("base", in: properties),
			issue: value("issue", in: properties),
			bodyLines: lines,
			bodyStartLine: frontmatterLineCount + 1,
		)
		draft.readIssueProperties(properties)

		if let titleIndex = lines.firstIndex(where: { $0.hasPrefix(titlePrefix) }) {
			let titleLine = frontmatterLineCount + titleIndex + 1
			draft.title = lines[titleIndex].dropFirst(titlePrefix.count).trimmingCharacters(in: .whitespaces)
			draft.bodyLines = Array(lines[(titleIndex + 1)...])
			draft.bodyStartLine = titleLine + 1
		}
		return draft
	}

	/// Whether `line` opens or closes frontmatter.
	static func isDelimiter(_ line: String) -> Bool {
		line.trimmingCharacters(in: .whitespaces) == "---"
	}
}

// MARK: - Private Helpers

extension Draft {
	/// Reads the properties only an issue draft has, recording an error for each one with the wrong
	/// shape.
	private mutating func readIssueProperties(_ properties: Yams.Node.Mapping) {
		labels = list("labels", in: properties)
		assignees = list("assignees", in: properties)
		blockedBy = list("blocked by", in: properties)

		switch properties["parent"] {
			case nil:
				break
			case let .scalar(scalar)?:
				parent = Self.clean(scalar.string)
			default:
				propertyErrors.append(
					"`parent` isn't one link. Write it as one quoted link, like `parent: \"[[Draft]]\"`."
				)
		}
	}

	/// The values of the list `key`, which can also be a single value. Records an error when a value
	/// isn't text, which is how YAML reads a wiki link without quotes.
	private mutating func list(_ key: String, in properties: Yams.Node.Mapping) -> [String] {
		let nodes: [Yams.Node] = switch properties[key] {
			case nil: []
			case let .sequence(sequence)?: Array(sequence)
			case let node?: [node]
		}
		var values: [String] = []
		for node in nodes {
			guard let scalar = node.scalar else {
				propertyErrors.append(
					"A value of `\(key)` isn't text. Put each link in quotes, like `- \"[[Draft]]\"`."
				)
				continue
			}

			if let text = Self.clean(scalar.string) {
				values.append(text)
			}
		}
		return values
	}

	/// The text of `key`, or `nil` when it's missing, empty, `~`, or `null`.
	private static func value(_ key: String, in properties: Yams.Node.Mapping) -> String? {
		properties[key]?.scalar.flatMap { clean($0.string) }
	}

	/// The text without surrounding whitespace, or `nil` when it's empty, `~`, or `null`.
	private static func clean(_ text: String) -> String? {
		let trimmed = text.trimmingCharacters(in: .whitespaces)
		return ["", "~", "null"].contains(trimmed) ? nil : trimmed
	}

	private static func parseProperties(_ yaml: String) throws -> Yams.Node.Mapping {
		let node: Yams.Node?
		do {
			node = try Yams.compose(yaml: yaml)
		} catch {
			throw RuntimeError("The draft's frontmatter isn't valid YAML. \(error)")
		}
		switch node {
			case nil:
				return Yams.Node.Mapping([])
			case let .mapping(mapping)?:
				return mapping
			default:
				throw RuntimeError("The draft's frontmatter isn't a list of properties.")
		}
	}
}
