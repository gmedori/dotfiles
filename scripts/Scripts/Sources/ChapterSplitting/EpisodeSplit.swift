import Foundation
import Subprocess

/// How to split one long title into episodes at its chapters, with mkvmerge.
public struct EpisodeSplit: Hashable, Sendable {
	/// The chapters in each episode, in order, counted from 1. The episodes don't overlap.
	public var episodes: [ClosedRange<UInt>]

	/// The number of chapters in the title, or `nil` when the count isn't known. mkvmerge splits off the chapters
	/// after the last episode only when the count is known, and leaves those chapters at the end of the last
	/// episode's file otherwise.
	public var chapterCount: UInt? = nil

	/// The chapter each episode starts at, in order.
	public var startingChapters: [UInt] {
		episodes.map(\.lowerBound)
	}

	/// The chapters mkvmerge splits the title at, in order: where each episode starts, and where each run of
	/// chapters outside the episodes starts.
	public var splitChapters: [UInt] {
		var chapters: [UInt] = []
		for (index, episode) in episodes.enumerated() {
			chapters.append(episode.lowerBound)
			let nextChapter = episode.upperBound + 1
			if index + 1 < episodes.count {
				if nextChapter < episodes[index + 1].lowerBound {
					chapters.append(nextChapter)
				}
			} else if let chapterCount, nextChapter <= chapterCount {
				chapters.append(nextChapter)
			}
		}
		return chapters
	}

	/// The chapters mkvmerge splits the title at, as comma-separated values ready for mkvmerge's `--split chapters:`.
	public var chapterList: String {
		splitChapters.map(String.init(_:)).joined(separator: ",")
	}

	/// The names of the files `split(fileAtPath:)` makes from chapters outside the episodes, like the chapters
	/// before the first episode or after the last.
	public var nonEpisodeFileNames: [String] {
		let episodeStarts = Set(startingChapters)
		return fileStartingChapters.enumerated().compactMap { index, chapter in
			episodeStarts.contains(chapter) ? nil : Self.intermediateFileName(UInt(index + 1))
		}
	}

	/// The chapter each of mkvmerge's files starts at, in the order mkvmerge numbers the files. mkvmerge makes a file
	/// from the chapters before the first split chapter when there are any.
	private var fileStartingChapters: [UInt] {
		guard let first = splitChapters.first, first > 1 else { return splitChapters }

		return [1] + splitChapters
	}

	/// Creates a split into `episodes`, each a run of chapters, in a title with `chapterCount` chapters.
	public init(episodes: [ClosedRange<UInt>], chapterCount: UInt? = nil) {
		self.episodes = episodes
		self.chapterCount = chapterCount
	}

	/// Creates a split of `episodeCount` episodes, each `chaptersPerEpisode` chapters long, starting at
	/// `firstChapter`, in a title with `chapterCount` chapters. `chaptersPerEpisode` has to be at least 1.
	public init(firstChapter: UInt, chaptersPerEpisode: UInt, episodeCount: UInt, chapterCount: UInt? = nil) {
		precondition(chaptersPerEpisode > 0, "An episode needs at least one chapter.")
		let episodes = (0 ..< episodeCount).map { index in
			let first = firstChapter + index * chaptersPerEpisode
			return first ... first + chaptersPerEpisode - 1
		}
		self.init(episodes: episodes, chapterCount: chapterCount)
	}

	/// The files `split(fileAtPath:)` makes for the episodes, in order, each with its episode's name. The first
	/// holds episode `firstEpisodeNumber`, and `format` names each one. mkvmerge numbers the files from the start
	/// of the title, so a file from chapters outside the episodes takes a number too.
	public func episodeFiles(startingAt firstEpisodeNumber: UInt, namedBy format: EpisodeNameFormat) -> [EpisodeFile] {
		let fileStarts = fileStartingChapters
		return episodes.enumerated().compactMap { index, episode in
			guard let fileIndex = fileStarts.firstIndex(of: episode.lowerBound) else { return nil }

			return EpisodeFile(
				intermediateName: Self.intermediateFileName(UInt(fileIndex + 1)),
				episodeName: format.name(forEpisode: firstEpisodeNumber + UInt(index)),
			)
		}
	}

	/// The arguments that make mkvmerge split the file at `inputPath` into the files that
	/// `episodeFiles(startingAt:namedBy:)` lists, in the folder mkvmerge runs in.
	public func mkvmergeArguments(forFileAtPath inputPath: String) -> [String] {
		["-o", Self.intermediateFileFormat, "--split", "chapters:\(chapterList)", inputPath]
	}

	/// Splits the file at `inputPath` with `mkvmerge` into the files that `episodeFiles(startingAt:namedBy:)` lists,
	/// in the current folder. mkvmerge prints its progress to the terminal. Returns whether mkvmerge succeeded, and
	/// throws only when it can't be run.
	public func split(fileAtPath inputPath: String) async throws -> Bool {
		let result = try await Subprocess.run(
			.name("mkvmerge"),
			arguments: Arguments(mkvmergeArguments(forFileAtPath: inputPath)),
			input: .standardInput,
			output: .currentStandardOutput,
			error: .currentStandardError,
		)
		return result.terminationStatus.isSuccess
	}
}

// MARK: - Supporting Types

extension EpisodeSplit {
	/// A file that mkvmerge makes in the split, and the name it takes for its episode.
	public struct EpisodeFile: Hashable, Sendable {
		/// The name mkvmerge gives the file.
		public var intermediateName: String

		/// The name the file takes for its episode.
		public var episodeName: String
	}
}

// MARK: - Static Members

extension EpisodeSplit {
	/// The names mkvmerge gives the files it splits into, with `%03d` where mkvmerge puts each file's number,
	/// counted from 1 and padded to three digits.
	static let intermediateFileFormat = "output-%03d.mkv"

	/// The number of digits mkvmerge pads a file's number to, as `intermediateFileFormat` asks.
	private static let intermediateFileNumberDigits = 3

	/// The name mkvmerge gives the file numbered `fileNumber`, counted from 1.
	public static func intermediateFileName(_ fileNumber: UInt) -> String {
		let number = fileNumber.formatted(
			.number
				.precision(.integerLength(intermediateFileNumberDigits))
				.grouping(.never)
		)
		return "output-\(number).mkv"
	}
}
