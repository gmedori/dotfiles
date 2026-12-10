import Foundation

/// The stand-in for a link to an issue draft that's filed in the same batch as the draft linking it.
///
/// A placeholder is a Markdown link whose destination is `github-draft:` and the linked draft's path
/// from the vault root, like `[the list](github-draft:Teleport/GitHub%20Drafts/List.md)`. A link
/// written without display text shows the same token as its text. The token names the draft rather
/// than its place in the batch, so a placeholder left in an issue's body by a run that stopped
/// partway still says which draft it stands for when `create` runs again. Once the linked draft is
/// filed, `fill(_:with:)` turns the placeholder into a link to its issue, like `[core#1234](<url>)`.
enum IssuePlaceholder {
	/// What every placeholder's token starts with.
	static let scheme = "github-draft:"

	/// The characters a path keeps in a token. Every other character is percent-encoded, so a
	/// token never ends a Markdown link early.
	static let allowedCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~/"))

	/// The placeholder for a link to the draft at `draftPath`, from the vault root, showing
	/// `display`, or the token itself when there's none.
	static func link(to draftPath: String, display: String?) -> String {
		let token = token(for: draftPath)
		return "[\(display ?? token)](\(token))"
	}

	/// The token that stands for the draft at `draftPath`.
	static func token(for draftPath: String) -> String {
		scheme + (draftPath.addingPercentEncoding(withAllowedCharacters: allowedCharacters) ?? draftPath)
	}

	/// The paths from the vault root of the drafts that `body`'s placeholders stand for, in the order
	/// they first appear.
	static func drafts(in body: String) -> [String] {
		var paths: [String] = []
		for match in body.matches(of: #/github-draft:([A-Za-z0-9\-._~/%]+)/#) {
			let path = String(match.output.1).removingPercentEncoding ?? String(match.output.1)
			if !paths.contains(path) {
				paths.append(path)
			}
		}
		return paths
	}

	/// `body` with each placeholder for a draft in `issues`, by path from the vault root, turned into
	/// a link to its issue. Placeholders for other drafts stay as they are.
	static func fill(_ body: String, with issues: [String: IssueReference]) -> String {
		body
			.replacing(#/\[(github-draft:[A-Za-z0-9\-._~/%]+)\]/#) { match in
				issue(for: match.output.1, in: issues).map { "[\($0.linkText)]" } ?? String(match.output.0)
			}
			.replacing(#/\((github-draft:[A-Za-z0-9\-._~/%]+)\)/#) { match in
				issue(for: match.output.1, in: issues).map { "(\($0.url))" } ?? String(match.output.0)
			}
	}
}

// MARK: - Private Helpers

extension IssuePlaceholder {
	/// The issue in `issues` for the draft that `token` stands for.
	private static func issue(for token: Substring, in issues: [String: IssueReference]) -> IssueReference? {
		let encoded = String(token.dropFirst(scheme.count))
		return issues[encoded.removingPercentEncoding ?? encoded]
	}
}
