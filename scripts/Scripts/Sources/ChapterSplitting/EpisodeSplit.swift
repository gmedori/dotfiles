import Foundation
import Subprocess

/// How to split one long title into episodes at its chapters, with mkvmerge.
public struct EpisodeSplit: Hashable, Sendable {
	/// The chapter the first episode starts at, counted from 1.
	public var firstChapter: UInt

	/// The number of chapters in each episode.
	public var chaptersPerEpisode: UInt

	/// The number of episodes to make.
	public var episodeCount: UInt

	/// The chapter each episode starts at, in order.
	public var startingChapters: [UInt] {
		(0 ..< episodeCount).map { firstChapter + $0 * chaptersPerEpisode }
	}

	/// The chapters each episode starts at, as comma-separated values ready for mkvmerge's `--split chapters:`.
	public var chapterList: String {
		startingChapters.map(String.init(_:)).joined(separator: ",")
	}

	/// The name of the file `split(fileAtPath:)` makes from the chapters before `firstChapter`, which isn't an
	/// episode, or `nil` when the first episode starts at chapter 1.
	public var leadingFileName: String? {
		firstChapter > 1 ? Self.intermediateFileName(1) : nil
	}

	/// Creates a split of `episodeCount` episodes, each `chaptersPerEpisode` chapters long, starting at
	/// `firstChapter`.
	public init(firstChapter: UInt, chaptersPerEpisode: UInt, episodeCount: UInt) {
		self.firstChapter = firstChapter
		self.chaptersPerEpisode = chaptersPerEpisode
		self.episodeCount = episodeCount
	}

	/// The files `split(fileAtPath:)` makes for the episodes, in order, each with its episode's name. The first
	/// holds episode `firstEpisodeNumber`, and `format` names each one. mkvmerge numbers the files from the start
	/// of the title, so they come after the file named `leadingFileName` when there is one.
	public func episodeFiles(startingAt firstEpisodeNumber: UInt, namedBy format: EpisodeNameFormat) -> [EpisodeFile] {
		let leadingFileCount: UInt = leadingFileName == nil ? 0 : 1
		return (0 ..< episodeCount).map { index in
			EpisodeFile(
				intermediateName: Self.intermediateFileName(leadingFileCount + index + 1),
				episodeName: format.name(forEpisode: firstEpisodeNumber + index),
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
