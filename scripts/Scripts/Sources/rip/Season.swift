import ChapterSplitting
import CommandKit
import Foundation
import VideoShrinking

/// A season of a TV show, which `rip tv` files episodes into.
struct Season: Hashable, Sendable {
	/// The show's name, like "Pokemon".
	var show: String

	/// The season's number.
	var number: UInt

	/// The name a new folder for the season gets after its number, like "Johto League Champions".
	var name: String? = nil

	/// The format each episode's file is named by, like `Pokemon - S04E%n.mkv`.
	var episodeNameFormat: EpisodeNameFormat {
		EpisodeNameFormat("\(show) - S\(paddedNumber)E%n.mkv")
	}

	/// The name of a new folder for the season, like `Season 04` or `Season 04 - Johto League Champions`.
	var folderName: String {
		["Season \(paddedNumber)", name].compactMap(\.self).joined(separator: " - ")
	}

	/// The season's number, padded to two digits.
	private var paddedNumber: String {
		number.formatted(.number.precision(.integerLength(Self.numberDigits)).grouping(.never))
	}

	/// Creates season `number` of `show`. Throws when the show's name is empty, or when it or `name` has a `/`,
	/// since each one names a folder.
	init(show: String, number: UInt, name: String? = nil) throws {
		guard !show.isEmpty, !show.contains("/") else {
			throw RuntimeError("The show's name can't be empty or have a /, since the show's folder has the same name.")
		}
		guard name.map({ !$0.isEmpty && !$0.contains("/") }) ?? true else {
			throw RuntimeError(
				"The season's name can't be empty or have a /, since the season's folder has the same name."
			)
		}

		self.show = show
		self.number = number
		self.name = name
	}

	/// The season's folder in `library`. It's the show's folder for the season's number, whatever its name, or a
	/// new folder named `folderName` when the show has none. Throws when the show has more than one.
	func folder(in library: Library) throws -> URL {
		let showFolder = library.tvShowsFolder.appending(path: show, directoryHint: .isDirectory)
		// Ignoring the error here means a show the library doesn't have yet gets a new folder for the season.
		let names = (try? FileManager.default.contentsOfDirectory(atPath: showFolder.path(percentEncoded: false))) ?? []
		let seasonFolders = names
			.filter { Self.seasonNumber(inFolderNamed: $0) == number }
			.map { showFolder.appending(path: $0, directoryHint: .isDirectory) }
			.filter(Ripper.isFolder)
		guard seasonFolders.count <= 1 else {
			let paths = seasonFolders.map { "  \($0.path(percentEncoded: false))" }.sorted()
			throw RuntimeError(
				(["\(show) has more than one folder for season \(number):"] + paths).joined(separator: "\n")
			)
		}

		return seasonFolders.first ?? showFolder.appending(path: folderName, directoryHint: .isDirectory)
	}
}

// MARK: - Static Members

extension Season {
	/// The number of digits a season's number is padded to.
	private static let numberDigits = 2

	/// The number of the season a folder named `name` holds, like 4 for `Season 04 - Johto League Champions`, or
	/// `nil` when it isn't named for a season.
	private static func seasonNumber(inFolderNamed name: String) -> UInt? {
		guard let match = name.wholeMatch(of: #/Season (\d+)(?: - .+)?/#) else { return nil }

		return UInt(match.1)
	}
}
