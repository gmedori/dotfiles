import ChapterSplitting
import CommandKit
import Foundation

/// The title `rip tv` splits into episodes at its chapters, and where each episode goes in the library.
struct SplitPlan: Hashable, Sendable {
	/// The season's folder in the library.
	var folder: URL

	/// The title to rip and split.
	var title: Disc.Title

	/// The chapters to split the title at.
	var split: EpisodeSplit

	/// The files mkvmerge makes for the episodes, in order, with the names they're filed under.
	var episodeFiles: [EpisodeSplit.EpisodeFile]

	/// Plans the split of title `titleNumber` on `disc`, or of its longest title when `titleNumber` is `nil`, into
	/// episodes of `season` numbered from `firstEpisode`. Throws when the disc has no such title, or when an episode
	/// would start past the title's last chapter.
	init(
		season: Season,
		firstEpisode: UInt,
		titleNumber: Int?,
		split: EpisodeSplit,
		disc: Disc,
		library: Library,
	) throws {
		if let titleNumber {
			self.title = try disc.title(titleNumber)
		} else if let longest = disc.longestTitle {
			self.title = longest
		} else {
			throw RuntimeError("MakeMKV found no titles on \(disc.name) that are long enough to rip.")
		}

		guard split.firstChapter > 0, split.chaptersPerEpisode > 0, split.episodeCount > 0 else {
			throw RuntimeError(
				"A split needs a first chapter, a number of chapters per episode, and a number of episodes."
			)
		}

		if let lastStart = split.startingChapters.last, lastStart > title.chapterCount {
			throw RuntimeError(
				"Title \(title.number) has \(title.chapterCount) chapters, so its last episode can't start at chapter \(lastStart)."
			)
		}

		self.split = split
		self.folder = try season.folder(in: library)
		self.episodeFiles = split.episodeFiles(startingAt: firstEpisode, namedBy: season.episodeNameFormat)
	}

	/// The episode that mkvmerge writes as file `fileNumber`, counted from 1, or `nil` when that file isn't an
	/// episode, like the one with the chapters before the first episode.
	func episodeFile(numbered fileNumber: UInt) -> EpisodeSplit.EpisodeFile? {
		let name = EpisodeSplit.intermediateFileName(fileNumber)
		return episodeFiles.first { $0.intermediateName == name }
	}
}
