import CommandKit
import Foundation
import VideoShrinking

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
			throw RuntimeError("The movie's name has to be a title and year, like \"Trolls (2016)\".")
		}

		let feature: Disc.Title
		if let featureNumber {
			feature = try disc.title(featureNumber)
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
				try PlannedFile(title: disc.title(extra.titleNumber), fileName: extra.fileName)
			}
	}
}
