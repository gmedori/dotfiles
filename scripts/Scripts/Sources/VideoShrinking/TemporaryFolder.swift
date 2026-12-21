import Foundation

/// A folder for files that are only needed while a copy is being planned or made.
struct TemporaryFolder: Sendable {
	/// Where the folder is.
	let url: URL

	/// Creates an empty folder among the system's temporary files.
	init() throws {
		self.url = FileManager.default
			.temporaryDirectory
			.appending(path: "shrink-\(UUID().uuidString)", directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
	}

	/// Deletes the folder and everything in it.
	func delete() {
		// Ignoring the error here means files that can't be deleted stay until macOS empties its temporary folder.
		try? FileManager.default.removeItem(at: url)
	}
}
