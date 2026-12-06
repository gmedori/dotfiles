import CommandKit
import Foundation

/// The titles `rip movie` rips from a disc, and where each one goes in the library.
struct MoviePlan: Hashable, Sendable {
	/// The movie's folder in the library, named for the movie.
	var folder: URL

	/// The titles to rip, the feature first and then the extras in the order they were given.
	var files: [PlannedFile]

	/// Plans the rip of the movie `name`, written as `Title (Year)`, from `disc` into `library`. The feature is
	/// title `featureNumber`, or the longest title when it's `nil`. Throws when the name isn't `Title (Year)`, or
	/// when a title number is missing from the disc or given twice.
	init(movie name: String, disc: Disc, featureNumber: Int?, extras: [Extra], library: Library) throws {
		guard name.wholeMatch(of: #/.+ \(\d{4}\)/#) != nil, !name.contains("/") else {
			throw RuntimeError("The movie's name has to be its title and year, like \"Trolls (2016)\".")
		}

		let feature: Disc.Title
		if let featureNumber {
			feature = try Self.title(featureNumber, on: disc)
		} else if let longest = disc.longestTitle {
			feature = longest
		} else {
			throw RuntimeError("MakeMKV found no titles on \(disc.name) that are long enough to rip.")
		}

		let numbers = [feature.number] + extras.map(\.titleNumber)
		if let repeated = numbers.first(where: { number in numbers.count { $0 == number } > 1 }) {
			throw RuntimeError("Title \(repeated) is given more than once.")
		}

		let fileNames = extras.map(\.fileName)
		if let repeated = fileNames.first(where: { name in fileNames.count { $0 == name } > 1 }) {
			throw RuntimeError("More than one extra would be named \(repeated).")
		}

		self.folder = library.moviesFolder.appending(path: name, directoryHint: .isDirectory)
		self.files = try [PlannedFile(title: feature, fileName: "\(name).mkv")]
			+ extras.map { extra in
				try PlannedFile(title: Self.title(extra.titleNumber, on: disc), fileName: extra.fileName)
			}
	}
}

// MARK: - Supporting Types

extension MoviePlan {
	/// A title to rip, and the name of its file in the movie's folder.
	struct PlannedFile: Hashable, Sendable {
		/// The title on the disc.
		var title: Disc.Title

		/// The name of the title's file in the movie's folder.
		var fileName: String
	}
}

// MARK: - Static Members

extension MoviePlan {
	/// Title `number` on `disc`, or an error saying the disc has no such title.
	private static func title(_ number: Int, on disc: Disc) throws -> Disc.Title {
		guard let title = disc.titles.first(where: { $0.number == number }) else {
			throw RuntimeError("\(disc.name) has no title \(number). Run `rip info` to list its titles.")
		}

		return title
	}
}
