import ArgumentParser
import Foundation
import VideoShrinking

@main
struct Shrink: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "shrink",
		abstract: "Makes compressed copies of movies and TV episodes in the Jellyfin library.",
		discussion: """
			Each copy goes beside the original, with " - Compressed" at the end of its name, so Jellyfin shows the two as \
			versions of the same video. Jellyfin does that for episodes from version 12. The originals never change.

			  shrink "Trolls (2016)" "Kung Fu Panda 2 (2011)"

			--season picks a season of a show, and --episodes picks episodes of the season.

			  shrink "Avatar - The Last Airbender" --season 1 --episodes 1-4,7

			The video is compressed to HEVC, and scaled down to 1080p when it's larger. The copy keeps the subtitles, the \
			chapters, and each language's regular soundtrack. Lossless audio is left out, or converted to AC3 when a \
			language has nothing else, and commentary and audio description are left out.

			Discs rarely say which tracks are commentary, so shrink listens to the tracks with the Mac's on-device speech \
			and language models. It asks which tracks to keep when it can't tell. --audio answers ahead of time.

			shrink runs ffmpeg and ffprobe from FFmpeg, and mkvpropedit from MKVToolNix.
			""",
	)

	@Argument(help: "The movies' titles and years, like \"Trolls (2016)\", or one show's name with --season")
	var names: [String]

	@Option(help: "The number of the season to compress, when the name is a show's")
	var season: Int?

	@Option(help: "The numbers of the season's episodes to compress, like 1-4,7. Defaults to every episode.")
	var episodes: EpisodeNumbers?

	@Option(
		help: ArgumentHelp(
			"The numbers of the audio tracks to keep, as --dry-run and ffprobe show them, like 2,3,4.",
			valueName: "numbers",
		),
		transform: Self.trackNumbers,
	)
	var audio: [Int] = []

	@Flag(help: "Compress videos that are already small, which are skipped otherwise.")
	var force = false

	@Flag(help: "Show which audio tracks each copy would have, without making the copies.")
	var dryRun = false

	@Option(help: "The library's folder, which holds Movies, TV Shows, and Inbox")
	var library = Library.gyaradosRoot

	func validate() throws {
		guard !names.isEmpty else {
			throw ValidationError("Give the name of a movie or show to compress.")
		}
		guard season == nil || names.count == 1 else {
			throw ValidationError("--season goes with one show at a time.")
		}
		guard season != nil || episodes == nil else {
			throw ValidationError("--episodes needs --season.")
		}
	}

	func run() async throws {
		let library = Library(root: URL(filePath: library, directoryHint: .isDirectory))
		let files = if let season {
			try library.episodeFiles(of: names[0], season: season, episodes: episodes?.numbers ?? [])
		} else {
			try names.map(library.movieFile(named:))
		}
		let options = VideoShrinker.Options(
			audioTracks: audio,
			isForced: force,
			isDryRun: dryRun,
		)
		try await VideoShrinker(library: library).shrink(files, options: options)
	}
}

// MARK: - Static Members

extension Shrink {
	/// The track numbers in `text`, which lists them separated by commas, like `2,3,4`.
	static func trackNumbers(_ text: String) throws -> [Int] {
		try text.split(separator: ",", omittingEmptySubsequences: false).map { number in
			guard let number = Int(number.trimmingCharacters(in: .whitespaces)), number >= 0 else {
				throw ValidationError("--audio takes track numbers separated by commas, like 2,3,4.")
			}

			return number
		}
	}
}
