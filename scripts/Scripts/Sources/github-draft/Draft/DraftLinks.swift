import Foundation

/// Finds the issue drafts that a draft's wiki links point at.
///
/// GitHub can't open a note in the vault, so a draft's wiki links can only point at issue drafts,
/// which stand for their issues. A filed issue draft's link becomes a link to its issue, and an
/// unfiled one has to be filed in the same batch, so the link can be filled in once its issue
/// exists.
struct DraftLinks {
	/// The vault the draft is in, which resolves its links.
	let vault: VaultFiles
	/// The folder the draft is in.
	let noteDirectory: URL

	/// What `link`, a wiki link's target, points at. Any heading or block after a `#` is dropped,
	/// since an issue can only be linked as a whole.
	func target(of link: String) -> Target {
		let name = String(link.prefix { $0 != "#" }).trimmingCharacters(in: .whitespaces)
		guard !name.isEmpty else {
			return .invalid("which points at a heading in the draft itself, and GitHub can't open it")
		}

		let file: URL
		switch vault.resolve(name.lowercased().hasSuffix(".md") ? name : name + ".md", from: noteDirectory) {
			case let .found(url):
				file = url
			case let .ambiguous(urls):
				let paths = urls.map { "`\(vault.relativePath(of: $0))`" }.joined(separator: ", ")
				return .invalid("but more than one note matches it (\(paths)). Link it by its path from the vault root")
			case .missing:
				if case .found = vault.resolve(name, from: noteDirectory) {
					return .invalid(Self.notAnIssueDraft)
				}
				return .invalid("but no note in the vault matches it")
		}

		let draft: Draft
		do {
			draft = try Draft.parse(String(contentsOf: file, encoding: .utf8))
		} catch {
			return .invalid("whose frontmatter can't be read. \(error)")
		}
		guard draft.kind == .issue else {
			return .invalid(Self.notAnIssueDraft)
		}

		if let issue = draft.filedIssue {
			return .filed(issue)
		}
		guard draft.issue == nil else {
			return .invalid("whose `issue` property isn't a link to an issue on GitHub")
		}

		return .unfiled(VaultFiles.canonical(file))
	}
}

// MARK: - Supporting Types

extension DraftLinks {
	/// What a wiki link points at.
	enum Target: Equatable {
		/// An issue draft that's been filed as this issue.
		case filed(IssueReference)
		/// An issue draft that hasn't been filed, at this file.
		case unfiled(URL)
		/// Anything a draft can't link to. The text finishes a sentence that names the link, like
		/// "Line 4 links `[[Note]]`, but no note in the vault matches it."
		case invalid(String)
	}
}

// MARK: - Static Members

extension DraftLinks {
	/// The end of the sentence for a link to a note that isn't an issue draft.
	static let notAnIssueDraft = "which isn't an issue draft, and GitHub can't open other notes in the vault"
}
