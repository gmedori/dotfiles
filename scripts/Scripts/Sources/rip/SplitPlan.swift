import ChapterSplitting
import CommandKit
import Foundation
import VideoShrinking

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

	/// The title's chapters that aren't in an episode, in order, which are deleted after the split.
	var leftoverChapters: [UInt] {
		let chapterCount = UInt(title.chapterCount)
		guard chapterCount > 0 else { return [] }

		return (1 ... chapterCount).filter { chapter in
			!split.episodes.contains { $0.contains(chapter) }
		}
	}

	/// Plans the split of title `titleNumber` on `disc`, or of the longest title when `titleNumber` is `nil`, at the
	/// chapters `split` gives, into episodes of `season` numbered from `firstEpisode`. The chapters after the last
	/// episode are split off too. Throws when the disc has no such title, or when an episode would start past the
	/// title's last chapter.
	init(
		season: Season,
		firstEpisode: UInt,
		titleNumber: Int?,
		split: EpisodeSplit,
		disc: Disc,
		library: Library,
	) throws {
		let title = try Self.title(titleNumber, on: disc)
		guard let lastStart = split.startingChapters.last, split.startingChapters.allSatisfy({ $0 > 0 }) else {
			throw RuntimeError("A split needs at least one episode, starting at chapter 1 or later.")
		}
		guard lastStart <= UInt(title.chapterCount) else {
			throw RuntimeError(
				"Title \(title.number) has \(title.chapterCount) chapters, so the last episode can't start at chapter \(lastStart)."
			)
		}

		try self.init(
			season: season,
			firstEpisode: firstEpisode,
			title: title,
			split: EpisodeSplit(episodes: split.episodes, chapterCount: UInt(title.chapterCount)),
			library: library,
		)
	}

	/// Plans the split of title `titleNumber` on `disc`, or of the longest title when `titleNumber` is `nil`, at the
	/// title's segments, into episodes of `season` numbered from `firstEpisode`. Each segment with more than one
	/// chapter is an episode, and the chapters in the other segments are left over. Throws when the title's segments
	/// don't make an episode, or make episodes shorter than `minimumEpisodeLength` on average.
	init(
		season: Season,
		firstEpisode: UInt,
		segmentsOf titleNumber: Int?,
		disc: Disc,
		library: Library,
	) throws {
		let title = try Self.title(titleNumber, on: disc)
		let episodes = Self.episodeChapters(in: title)
		guard !episodes.isEmpty else {
			throw RuntimeError(
				"""
				The segments of title \(title.number) don't line up with episodes. Run `rip info` to list the \
				title's chapters, then pass --split-first, --split-step, and --split-count.
				"""
			)
		}

		let averageLength = title.duration / episodes.count
		guard averageLength >= Self.minimumEpisodeLength else {
			let length = averageLength.formatted(.time(pattern: .minuteSecond))
			throw RuntimeError(
				"""
				Splitting title \(title.number) at the title's segments would make \(episodes.count) episodes of \
				about \(length) each, which is too short for an episode. Pass --split-first, --split-step, and \
				--split-count instead.
				"""
			)
		}

		try self.init(
			season: season,
			firstEpisode: firstEpisode,
			title: title,
			split: EpisodeSplit(episodes: episodes, chapterCount: UInt(title.chapterCount)),
			library: library,
		)
	}

	/// Plans the split of `title` at the chapters `split` gives, into episodes of `season` numbered from
	/// `firstEpisode`.
	private init(season: Season, firstEpisode: UInt, title: Disc.Title, split: EpisodeSplit, library: Library) throws {
		self.title = title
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

// MARK: - Static Members

extension SplitPlan {
	/// The shortest an episode from a title's segments can be on average. Anything shorter means the segments
	/// aren't episodes.
	static let minimumEpisodeLength: Duration = .seconds(minimumEpisodeMinutes * secondsPerMinute)

	/// `minimumEpisodeLength` in minutes.
	private static let minimumEpisodeMinutes = 15

	/// The number of seconds in a minute.
	private static let secondsPerMinute = 60

	/// The chapters in each segment of `title` with more than one chapter, which are the title's episodes when the
	/// title holds a TV disc's episodes. Empty when MakeMKV doesn't list the title's chapters in segments.
	static func episodeChapters(in title: Disc.Title) -> [ClosedRange<UInt>] {
		title.chapterSegments
			.filter { $0.count > 1 }
			.map { UInt($0.lowerBound) ... UInt($0.upperBound) }
	}

	/// Title `number` on `disc`, or the longest title when `number` is `nil`.
	private static func title(_ number: Int?, on disc: Disc) throws -> Disc.Title {
		if let number {
			return try disc.title(number)
		}
		guard let longest = disc.longestTitle else {
			throw RuntimeError("MakeMKV found no titles on \(disc.name) that are long enough to rip.")
		}

		return longest
	}
}
