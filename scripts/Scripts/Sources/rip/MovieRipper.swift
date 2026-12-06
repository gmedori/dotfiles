import CommandKit
import Darwin
import Foundation

/// Rips a movie from the disc into the library's inbox, then files it in the movie's folder.
struct MovieRipper: Sendable {
	/// The MakeMKV that reads and rips the disc.
	var makeMKV: MakeMKV

	/// The library the movie is filed into.
	var library: Library

	/// Rips the movie `name`, written as `Title (Year)`. The feature is title `featureNumber`, or the longest title
	/// when it's `nil`, and each of `extras` is ripped beside it. Nothing is ripped when a file is already where one
	/// of the rips would go.
	func rip(movie name: String, featureNumber: Int?, extras: [Extra]) async throws {
		try checkLibrary()
		let disc = try await makeMKV.readDiscShowingProgress()
		let plan = try MoviePlan(
			movie: name,
			disc: disc,
			featureNumber: featureNumber,
			extras: extras,
			library: library,
		)
		try checkDestinations(of: plan)
		let staging = try makeStagingFolder(for: disc)

		var rippedFiles: [URL] = []
		for file in plan.files {
			try await rippedFiles.append(rip(file, into: staging))
		}

		try FileManager.default.createDirectory(at: plan.folder, withIntermediateDirectories: false)
		for (file, rippedFile) in zip(plan.files, rippedFiles) {
			let destination = plan.folder.appending(path: file.fileName, directoryHint: .notDirectory)
			try FileManager.default.moveItem(at: rippedFile, to: destination)
		}
		print(
			"Filed \(plan.files.count) \(plan.files.count == 1 ? "file" : "files") in \(plan.folder.path(percentEncoded: false))"
		)

		try removeStagingFolder(staging)
	}
}

// MARK: - Private Helpers

extension MovieRipper {
	/// Throws unless the library's movies folder and inbox are there, which they aren't when Gyarados isn't mounted.
	private func checkLibrary() throws {
		for folder in [library.moviesFolder, library.inbox] where !Self.isFolder(folder) {
			throw RuntimeError(
				"There's no folder at \(folder.path(percentEncoded: false)). Make sure the library's drive is mounted."
			)
		}
	}

	/// Throws when the library already has a file where one of `plan`'s files would go.
	private func checkDestinations(of plan: MoviePlan) throws {
		let existing = plan.files
			.map { plan.folder.appending(path: $0.fileName, directoryHint: .notDirectory) }
			.filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
		guard existing.isEmpty else {
			let paths = existing.map { "  \($0.path(percentEncoded: false))" }
			throw RuntimeError((["The library already has these files:"] + paths).joined(separator: "\n"))
		}
	}

	/// Creates the folder in the inbox that `disc` is ripped into. Throws when it's there with files in it, which a
	/// rip that failed partway through leaves behind.
	private func makeStagingFolder(for disc: Disc) throws -> URL {
		let name = disc.name.isEmpty ? "Disc" : disc.name.replacing("/", with: "-")
		let folder = library.inbox.appending(path: name, directoryHint: .isDirectory)
		let contents = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
		guard contents.isEmpty else {
			throw RuntimeError(
				"\(folder.path(percentEncoded: false)) still has files from an earlier rip. Move or delete them first."
			)
		}

		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		return folder
	}

	/// Rips `file`'s title into `folder`, showing how far along the rip is.
	private func rip(_ file: MoviePlan.PlannedFile, into folder: URL) async throws -> URL {
		let duration = file.title.duration.formatted(.time(pattern: .hourMinuteSecond))
		let label = "Ripping title \(file.title.number) (\(duration)) as \(file.fileName)"
		var shownStatus: String? = nil
		let rippedFile = try await makeMKV.rip(file.title, into: folder) { progress in
			let percent = "\(Int(progress.fraction * Self.percentScale))%"
			let status = [progress.operation, percent].compactMap(\.self).joined(separator: " ")
			guard status != shownStatus else { return }

			shownStatus = status
			Terminal.clearLine()
			Terminal.echo("\(label)  \(status)")
			fflush(stdout)
		}
		Terminal.clearLine()
		print("\(label)  ✅")
		return rippedFile
	}

	/// Deletes the staging folder once every file has moved out of it. A folder that still has files in it stays.
	private func removeStagingFolder(_ folder: URL) throws {
		let contents = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
		guard contents.isEmpty else {
			print("Left \(folder.path(percentEncoded: false)) in place, since MakeMKV left other files in it.")
			return
		}

		try FileManager.default.removeItem(at: folder)
	}
}

// MARK: - Static Members

extension MovieRipper {
	/// The number a fraction is multiplied by to make a percentage.
	private static let percentScale = 100.0

	/// Whether there's a folder at `url`.
	private static func isFolder(_ url: URL) -> Bool {
		var isDirectory: ObjCBool = false
		return FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory)
			&& isDirectory.boolValue
	}
}
