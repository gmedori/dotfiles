import ChapterSplitting
import CommandKit
import Foundation
import VideoShrinking

/// The titles `rip tv` rips from a disc that has each episode in its own title, and where each one goes in the
/// library.
struct EpisodePlan: Hashable, Sendable {
	/// The season's folder in the library.
	var folder: URL

	/// The titles to rip, in the order of their episodes.
	var files: [PlannedFile]

	/// Plans the rip of titles `titleNumbers` from `disc` as episodes of `season`, in that order, numbered from
	/// `firstEpisode`. Every title on the disc is ripped, in order, when `titleNumbers` is empty. Throws when a
	/// title number is missing from the disc or given twice.
	init(season: Season, firstEpisode: UInt, titleNumbers: [Int], disc: Disc, library: Library) throws {
		let titles = try titleNumbers.isEmpty ? disc.titles : titleNumbers.map(disc.title)
		guard !titles.isEmpty else {
			throw RuntimeError("MakeMKV found no titles on \(disc.name) that are long enough to rip.")
		}

		let numbers = titles.map(\.number)
		if let repeated = numbers.first(where: { number in numbers.count { $0 == number } > 1 }) {
			throw RuntimeError("Title \(repeated) is given more than once.")
		}

		self.folder = try season.folder(in: library)
		let format = season.episodeNameFormat
		self.files = titles.enumerated().map { index, title in
			PlannedFile(title: title, fileName: format.name(forEpisode: firstEpisode + UInt(index)))
		}
	}
}
