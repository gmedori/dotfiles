import CommandKit
import Darwin
import Foundation
import VideoShrinking

/// Rips titles from the disc into the library's inbox, then files them in the library.
struct Ripper: Sendable {
	/// The MakeMKV that reads and rips the disc.
	var makeMKV: MakeMKV

	/// The library the rips are filed into.
	var library: Library

	/// The mkvmerge that splits a title into episodes.
	var mkvMerge = MKVMerge()

	/// What makes a compressed copy of each video once it's filed, or `nil` to make none.
	var shrinker: VideoShrinker? = nil

	/// Asks the user a question and returns whether the user agreed, on the terminal unless a test passes another
	/// way to answer.
	var confirm: @Sendable (_ question: String) -> Bool = Ripper.askOnTerminal

	/// Throws unless each of `folders` is there, which they aren't when the library's drive isn't mounted.
	func checkLibrary(has folders: [URL]) throws {
		for folder in folders where !Self.isFolder(folder) {
			throw RuntimeError(
				"There's no folder at \(folder.path(percentEncoded: false)). Make sure the library's drive is mounted."
			)
		}
	}

	/// Rips each of `files` from `disc` into a folder in the inbox, then moves them into `folder`. Nothing is
	/// ripped when a file is already where one of them would go.
	func rip(_ files: [PlannedFile], from disc: Disc, into folder: URL) async throws {
		let destinations = files.map { folder.appending(path: $0.fileName, directoryHint: .notDirectory) }
		try checkDestinations(destinations)
		let staging = try makeStagingFolder(for: disc)

		var rippedFiles: [URL] = []
		for file in files {
			try await rippedFiles.append(rip(file.title, into: staging, purpose: "as \(file.fileName)"))
		}

		try file(rippedFiles, as: destinations, in: folder)
		try removeStagingFolder(staging)
	}

	/// Throws when the library already has a file at one of `destinations`.
	func checkDestinations(_ destinations: [URL]) throws {
		let existing = destinations.filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
		guard existing.isEmpty else {
			let paths = existing.map { "  \($0.path(percentEncoded: false))" }
			throw RuntimeError((["The library already has these files:"] + paths).joined(separator: "\n"))
		}
	}

	/// Creates the folder in the inbox that `disc` is ripped into. Throws when it's there with files in it, which a
	/// rip that failed partway through leaves behind.
	func makeStagingFolder(for disc: Disc) throws -> URL {
		let name = disc.name.isEmpty ? "Disc" : disc.name.replacing("/", with: "-")
		let folder = library.inbox.appending(path: name, directoryHint: .isDirectory)
		let contents = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
		guard contents.isEmpty else {
			throw RuntimeError(
				"\(folder.path(percentEncoded: false)) still has files from an earlier rip. Move or delete those files first."
			)
		}

		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		return folder
	}

	/// Rips `title` into `folder`, showing how far along the rip is, and returns the file it ripped to. `purpose`
	/// ends the line that shows the rip, as in "Ripping title 1 (1:32:26) as Trolls (2016).mkv". makemkvcon fails
	/// on a title now and then, so a title that fails starts over, up to `ripTryCount` tries in all.
	func rip(_ title: Disc.Title, into folder: URL, purpose: String) async throws -> URL {
		let duration = title.duration.formatted(.time(pattern: .hourMinuteSecond))
		let description = "title \(title.number) (\(duration)) \(purpose)"
		for failedTry in 1 ..< Self.ripTryCount {
			do {
				return try await ripShowingProgress(title, into: folder, description: description)
			} catch {
				let details = String(describing: error).split(separator: "\n").map { "  \($0)" }
				print(details.joined(separator: "\n"))
				let nextTry = "try \(failedTry + 1) of \(Self.ripTryCount)"
				print("⚠️ Starting title \(title.number) over, \(nextTry).".colorized(foreground: .yellow))
				// Deleting what the failed try left means makemkvcon starts the title in an empty spot. Ignoring the
				// error here means a try that left no file goes on as well.
				try? FileManager.default.removeItem(at: folder.appending(path: title.outputFileName))
			}
		}
		return try await ripShowingProgress(title, into: folder, description: description)
	}

	/// Ejects the disc once every file from the disc is filed. A disc that won't eject gets only a warning, since
	/// the rip is done by then.
	func ejectDisc() async {
		do {
			try await makeMKV.ejectDisc()
			print("⏏️ Ejected the disc.")
		} catch {
			print("⚠️ Couldn't eject the disc. \(error)".colorized(foreground: .yellow))
		}
	}

	/// Makes compressed copies of `files`, which are rips that are already filed, when `rip` was asked for them.
	/// `retryArguments` are the arguments for `shrink` that make the same copies. When a copy fails, this throws with
	/// that command, and the rips stay filed.
	func shrinkCopies(of files: [URL], retryArguments: String) async throws {
		guard let shrinker else { return }

		do {
			try await shrinker.shrink(files)
		} catch {
			throw RuntimeError(
				"""
				\(error)
				The rip is filed. To try the compressed copies again, run:
				  shrink \(retryArguments)
				"""
			)
		}
	}

	/// Moves each of `files` to the destination at the same index in `destinations`, which are all in `folder`.
	/// Creates `folder`, and any folder it's in, when it isn't there.
	func file(_ files: [URL], as destinations: [URL], in folder: URL) throws {
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		for (file, destination) in zip(files, destinations) {
			try FileManager.default.moveItem(at: file, to: destination)
		}
		let count = "\(files.count) \(files.count == 1 ? "file" : "files")"
		print("📁 Filed \(count) in \(folder.path(percentEncoded: false), foreground: .cyan)")
	}

	/// Deletes the staging folder once every file has moved out of it. A folder that still has files in it stays.
	func removeStagingFolder(_ folder: URL) throws {
		let contents = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
		guard contents.isEmpty else {
			let message = "⚠️ Left \(folder.path(percentEncoded: false)) in the inbox, since the folder still holds other files."
			print(message.colorized(foreground: .yellow))
			return
		}

		try FileManager.default.removeItem(at: folder)
	}
}

// MARK: - Static Members

extension Ripper {
	/// The number a fraction is multiplied by to make a percentage.
	private static let percentScale = 100.0

	/// The most times `rip(_:into:purpose:)` tries to rip a title before giving up.
	private static let ripTryCount = 3

	/// `fraction`, from 0 to 1, as a whole percentage like "45%".
	static func percentage(_ fraction: Double) -> String {
		"\(Int(fraction * percentScale))%"
	}

	/// Replaces the current line with `label`, followed by `status` in yellow, to show how far along a step is.
	static func showProgress(_ label: String, status: String) {
		Terminal.clearLine()
		Terminal.echo("\(label)  \(status, foreground: .yellow)")
		fflush(stdout)
	}

	/// Asks `question` on the terminal and returns whether the answer starts with "y". No answer, like when standard
	/// input is closed, counts as no.
	static func askOnTerminal(_ question: String) -> Bool {
		Terminal.echo("\(question) [y/N] ")
		fflush(stdout)
		return readLine()?.lowercased().hasPrefix("y") == true
	}

	/// Whether there's a folder at `url`.
	static func isFolder(_ url: URL) -> Bool {
		var isDirectory: ObjCBool = false
		return FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory)
			&& isDirectory.boolValue
	}
}

// MARK: - Private Helpers

extension Ripper {
	/// Rips `title` into `folder` once, showing how far along the rip is on a line that starts with `description`,
	/// and returns the file it ripped to.
	private func ripShowingProgress(_ title: Disc.Title, into folder: URL, description: String) async throws -> URL {
		var shownStatus: String? = nil
		let rippedFile: URL
		do {
			rippedFile = try await makeMKV.rip(title, into: folder) { progress in
				let status = [progress.operation, Self.percentage(progress.fraction)]
					.compactMap(\.self)
					.joined(separator: " ")
				guard status != shownStatus else { return }

				shownStatus = status
				Self.showProgress("⏳ Ripping \(description)", status: status)
			}
		} catch {
			Terminal.clearLine()
			print("❌ Couldn't rip \(description)".colorized(foreground: .red))
			throw error
		}

		Terminal.clearLine()
		print("✅ Ripped \(description)".colorized(foreground: .green))
		return rippedFile
	}
}
