/// An issue on GitHub, read from its URL.
struct IssueReference: Codable, Equatable, Hashable, Sendable {
	/// The repository's owner, like `gravitational`.
	var owner: String
	/// The repository's name without its owner, like `core`.
	var name: String
	/// The issue's number.
	var number: Int

	/// The issue's URL.
	var url: String {
		"https://github.com/\(owner)/\(name)/issues/\(number)"
	}

	/// The text the vault links an issue with, like `core#1234`.
	var linkText: String {
		"\(name)#\(number)"
	}

	/// The issue as a Markdown link, like `[core#1234](https://github.com/gravitational/core/issues/1234)`,
	/// which is how a filed draft's `issue` property holds it.
	var markdownLink: String {
		"[\(linkText)](\(url))"
	}
}

// MARK: - Static Members

extension IssueReference {
	/// The issue at the first issue URL in `text`, which can be the URL itself or a Markdown link to
	/// it, or `nil` when `text` has no issue URL.
	static func parse(_ text: String) -> IssueReference? {
		guard
			let match = text.firstMatch(of: #/https://github\.com/([A-Za-z0-9_.\-]+)/([A-Za-z0-9_.\-]+)/issues/(\d+)/#),
			let number = Int(match.output.3)
		else {
			return nil
		}

		return IssueReference(owner: String(match.output.1), name: String(match.output.2), number: number)
	}

	/// The last issue URL in `gh` output.
	static func last(in output: String) -> IssueReference? {
		output
			.matches(of: #/https://github\.com/[^\s]+/issues/\d+/#)
			.last
			.flatMap { parse(String($0.output)) }
	}
}
