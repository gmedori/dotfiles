import Foundation
import System

/// Finds the files that a note's links point at, the way Obsidian resolves them.
///
/// A link that starts with `./` or `../` is a path from the note's folder, and one that starts with
/// `/` is a path from the vault root. Any other link is tried as a path from the note's folder and
/// then from the vault root. When neither exists, it's matched against every file in the vault by
/// file name, or by the end of its path when it has folders. Obsidian writes a bare file name when
/// no other file in the vault has that name, and attachments in this vault are saved to an
/// `assets/` folder beside the note, so a copy there wins when the name is shared.
///
/// Every URL is resolved through symlinks, so paths compare equal however they were reached.
final class VaultFiles {
	/// The vault's root, the folder that holds `.obsidian`.
	let root: URL

	/// Every file in the vault by file name, built the first time a link needs it.
	private lazy var filesByName: [String: [URL]] = Self.fileIndex(in: root)

	init(root: URL) {
		self.root = root.resolvingSymlinksInPath()
	}

	/// The file `link` points at, from a note in `noteDirectory`.
	func resolve(_ link: String, from noteDirectory: URL) -> Resolution {
		let noteDirectory = noteDirectory.resolvingSymlinksInPath()
		let isPath = link.hasPrefix("./") || link.hasPrefix("../") || link.hasPrefix("/")
		let candidates: [URL] = if link.hasPrefix("/") {
			[root.appending(path: String(link.dropFirst()))]
		} else if isPath {
			[noteDirectory.appending(path: link)]
		} else {
			[noteDirectory.appending(path: link), root.appending(path: link)]
		}
		if let match = candidates.map(\.standardizedFileURL).first(where: Self.isFile) {
			return .found(match.resolvingSymlinksInPath())
		}
		guard !isPath else {
			return .missing
		}

		let name = URL(filePath: link).lastPathComponent
		var matches = filesByName[name] ?? []
		if link.contains("/") {
			matches = matches.filter { $0.path(percentEncoded: false).hasSuffix("/" + link) }
		}
		switch matches.count {
			case 0:
				return .missing
			case 1:
				return .found(matches[0])
			default:
				let besideNote = noteDirectory.appending(path: "assets").appending(path: name).standardizedFileURL
				if
					let match = matches
						.first(where: { $0.path(percentEncoded: false) == besideNote.path(percentEncoded: false) })
				{
					return .found(match)
				}
				return .ambiguous(matches.sorted { $0.path(percentEncoded: false) < $1.path(percentEncoded: false) })
		}
	}

	/// The file at `path` from the vault root.
	func file(at path: String) -> URL {
		root.appending(path: path)
	}

	/// The file names that notes in the vault embed, in `![[…]]` embeds and in Markdown image
	/// paths. Notes in hidden folders, like the vault's trash, don't count.
	func embeddedFileNames() -> Set<String> {
		var names: Set<String> = []
		for note in Self.fileIndex(in: root).values.joined() where note.pathExtension.lowercased() == "md" {
			// Ignoring the error here means a note that can't be read doesn't keep any file.
			guard let text = try? String(contentsOf: note, encoding: .utf8) else { continue }

			for match in text
				.matches(of: /!\[\[(?<wiki>[^\]|#]+)|!\[[^\]]*\]\((?:<(?<angled>[^>]+)>|(?<path>[^)\s]+))/)
			{
				let path = String(match.output.angled ?? match.output.path ?? "")
				let target = match.output.wiki.map(String.init) ?? path.removingPercentEncoding ?? path
				names.insert(URL(filePath: target.trimmingCharacters(in: .whitespaces)).lastPathComponent)
			}
		}
		return names
	}

	/// The full paths of the files at `sources`, paths from the vault root, split into the ones no
	/// note embeds, which can go to the Trash, and the ones another note still embeds.
	func trashAndKept(_ sources: [String]) -> (trash: [String], kept: [String]) {
		let embedded = embeddedFileNames()
		let files = sources.map { file(at: $0) }
		return (
			files.filter { !embedded.contains($0.lastPathComponent) }.map { $0.path(percentEncoded: false) },
			files.filter { embedded.contains($0.lastPathComponent) }.map { $0.path(percentEncoded: false) },
		)
	}

	/// The file's path from the vault root, or its full path when it's outside the vault.
	func relativePath(of file: URL) -> String {
		let path = file.resolvingSymlinksInPath().path(percentEncoded: false)
		var rootPath = root.path(percentEncoded: false)
		if !rootPath.hasSuffix("/") {
			rootPath += "/"
		}
		return path.hasPrefix(rootPath) ? String(path.dropFirst(rootPath.count)) : path
	}
}

// MARK: - Supporting Types

extension VaultFiles {
	/// What a link points at.
	enum Resolution: Equatable {
		/// The one file that matches the link.
		case found(URL)
		/// No file matches the link.
		case missing
		/// More than one file in the vault matches the link, sorted by path.
		case ambiguous([URL])
	}
}

// MARK: - Static Members

extension VaultFiles {
	/// `url` with its symlinks resolved, so two URLs for the same file compare equal.
	static func canonical(_ url: URL) -> URL {
		URL(filePath: url.resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false))
	}

	/// The vault that holds `file`, or `nil` when no folder above it has an `.obsidian` folder.
	static func containing(_ file: URL) -> VaultFiles? {
		var directory = FilePath(file.resolvingSymlinksInPath().path(percentEncoded: false)).removingLastComponent()
		while true {
			var isDirectory: ObjCBool = false
			let marker = directory.appending(".obsidian")
			if FileManager.default.fileExists(atPath: marker.string, isDirectory: &isDirectory), isDirectory.boolValue {
				return VaultFiles(root: URL(filePath: directory.string, directoryHint: .isDirectory))
			}
			let parent = directory.removingLastComponent()
			if parent == directory || parent.isEmpty {
				return nil
			}
			directory = parent
		}
	}
}

// MARK: - Private Helpers

extension VaultFiles {
	private static func isFile(_ url: URL) -> Bool {
		var isDirectory: ObjCBool = false
		return FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory)
			&& !isDirectory.boolValue
	}

	private static func fileIndex(in root: URL) -> [String: [URL]] {
		var index: [String: [URL]] = [:]
		let enumerator = FileManager.default.enumerator(
			at: root,
			includingPropertiesForKeys: [.isRegularFileKey],
			options: [.skipsHiddenFiles],
		)
		while let url = enumerator?.nextObject() as? URL {
			// Ignoring the error here means a file whose type can't be read isn't matched by name.
			guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
				continue
			}

			index[url.lastPathComponent, default: []].append(url.resolvingSymlinksInPath())
		}
		return index
	}
}
