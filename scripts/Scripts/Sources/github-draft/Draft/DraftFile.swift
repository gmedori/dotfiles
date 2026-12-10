import CommandKit
import Foundation

/// Writes what filing an issue changes in its draft, leaving the rest of the file as it is.
enum DraftFile {
	/// Sets the draft's `status` to `submitted` and puts `issue`, with a link to `issue`, on the
	/// line below it, replacing any `issue` the draft already has.
	static func markFiled(_ file: URL, as issue: IssueReference) throws {
		var lines = try lines(of: file)
		let closing = try frontmatterEnd(in: lines, file: file)
		var properties = Array(lines[1 ..< closing])
		properties.removeAll { $0.hasPrefix("issue:") }
		let issueLine = "issue: '\(issue.markdownLink)'"
		if let status = properties.firstIndex(where: { $0.hasPrefix("status:") }) {
			properties[status] = "status: submitted"
			properties.insert(issueLine, at: status + 1)
		} else {
			properties += ["status: submitted", issueLine]
		}
		lines.replaceSubrange(1 ..< closing, with: properties)
		try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
	}

	/// Replaces everything after the draft's title line with `body`, leaving one blank line after
	/// the title.
	static func replaceBody(_ file: URL, with body: String) throws {
		let lines = try lines(of: file)
		let start = try frontmatterEnd(in: lines, file: file) + 1
		guard let title = lines[start...].firstIndex(where: { $0.hasPrefix("# ") }) else {
			throw RuntimeError("\(file.lastPathComponent) has no title line, so its body can't be replaced.")
		}

		let text = lines[...title].joined(separator: "\n") + "\n\n" + cleanedBody(body) + "\n"
		try text.write(to: file, atomically: true, encoding: .utf8)
	}

	/// `body` with Unix line endings and without leading or trailing blank lines, which is how a draft
	/// holds an issue's body. Two bodies that clean to the same text read the same on GitHub.
	static func cleanedBody(_ body: String) -> String {
		body.replacing("\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
	}
}

// MARK: - Private Helpers

extension DraftFile {
	private static func lines(of file: URL) throws -> [String] {
		try String(contentsOf: file, encoding: .utf8)
			.split(separator: "\n", omittingEmptySubsequences: false)
			.map(String.init)
	}

	/// The index of the line that closes the frontmatter.
	private static func frontmatterEnd(in lines: [String], file: URL) throws -> Int {
		guard
			lines.first.map(Draft.isDelimiter) == true,
			let closing = lines.dropFirst().firstIndex(where: Draft.isDelimiter)
		else {
			throw RuntimeError("\(file.lastPathComponent) has no frontmatter.")
		}

		return closing
	}
}
