import ArgumentParser
import ChapterSplitting
import Foundation
import VideoShrinking

/// Rips a TV disc's episodes and files them in the season's folder in the library.
struct TVShow: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "tv",
		abstract: "Rips a TV disc's episodes into the library.",
		discussion: """
			Each episode is ripped to TV Shows/<show>/Season NN/<show> - SNNENN.mkv, numbered \
			from --episode. An existing folder for the season is used whatever the folder's \
			name, and a new season folder is named with --season-name. Titles are ripped \
			into the library's Inbox folder first and moved into place once every title is \
			done. Nothing is ripped when a file is already where an episode would go.

			Without --titles or the --split options, rip reads the segments of the longest \
			title, which on a DVD of TV episodes usually hold one episode each. When the \
			segments make more than one episode, rip proposes splitting the title at the \
			segments and asks before ripping. Otherwise, every title is ripped as an \
			episode, in order. --split-title proposes a split of another title.

			  rip tv Pokemon --season 20 --episode 9 --episodes 7

			--titles picks which titles to rip as episodes, in order.

			  rip tv Pokemon --season 4 --episode 1 --titles 2,3,4,5

			To split a title at chapters you choose instead, as chapter-splitter does, \
			pass --split-first, --split-step, and --split-count.

			  rip tv Pokemon --season 4 --episode 1 --split-first 2 --split-step 4 --split-count 8

			Once the episodes of a split are filed, the rip of the whole title, and of any \
			chapters outside the episodes, is deleted.
			""",
	)

	@Argument(help: "The show's name, like \"Pokemon\"")
	var show: String

	@Option(help: "The season's number")
	var season: UInt

	@Option(help: "The name a new season folder gets after the season's number, like \"Johto League Champions\"")
	var seasonName: String?

	@Option(help: "The number of the disc's first episode")
	var episode: UInt

	@Option(
		help: """
			The number of episodes on the disc, like the count printed on the case. rip stops before ripping when \
			the disc would make a different number of episodes.
			"""
	)
	var episodes: UInt?

	@Option(
		help: ArgumentHelp(
			"The numbers `rip info` shows for the titles to rip as episodes, in order. Defaults to every title.",
			valueName: "numbers",
		),
		transform: Self.titleNumbers,
	)
	var titles: [Int] = []

	@Option(help: "The number `rip info` shows for the title to split into episodes. Defaults to the longest title.")
	var splitTitle: Int?

	@Option(help: "The chapter the first episode starts at, counted from 1")
	var splitFirst: UInt?

	@Option(help: "The number of chapters in each episode")
	var splitStep: UInt?

	@Option(help: "The number of episodes to split the title into")
	var splitCount: UInt?

	@Flag(help: "Make a compressed copy of each episode once they're filed, as `shrink` does.")
	var shrink = false

	@Option(help: "The library's folder, which holds TV Shows and Inbox")
	var library = Library.gyaradosRoot

	/// Where the options say the disc's episodes are.
	private var source: Ripper.EpisodeSource {
		if !titles.isEmpty {
			return .titles(titles)
		}
		if let splitFirst, let splitStep, let splitCount {
			let split = EpisodeSplit(firstChapter: splitFirst, chaptersPerEpisode: splitStep, episodeCount: splitCount)
			return .split(titleNumber: splitTitle, split)
		}
		if let splitTitle {
			return .segments(titleNumber: splitTitle)
		}
		return .automatic
	}

	func validate() throws {
		guard episodes != 0 else {
			throw ValidationError("--episodes has to be at least 1.")
		}

		let choosesChapters = splitFirst != nil || splitStep != nil || splitCount != nil
		guard splitTitle != nil || choosesChapters else { return }
		guard titles.isEmpty else {
			throw ValidationError(
				"--titles can't go with the --split options, since --titles rips each episode from a separate title."
			)
		}
		guard choosesChapters else { return }
		guard splitFirst != nil, splitStep != nil, splitCount != nil else {
			throw ValidationError(
				"Splitting a title at chosen chapters needs --split-first, --split-step, and --split-count."
			)
		}
		guard splitFirst != 0, splitStep != 0, splitCount != 0 else {
			throw ValidationError("--split-first, --split-step, and --split-count have to be at least 1.")
		}
	}

	func run() async throws {
		let library = Library(root: URL(filePath: library, directoryHint: .isDirectory))
		let ripper = Ripper(
			makeMKV: MakeMKV(),
			library: library,
			shrinker: shrink ? VideoShrinker(library: library) : nil,
		)
		let season = try Season(show: show, number: season, name: seasonName)
		try await ripper.rip(
			episodesOf: season,
			firstEpisode: episode,
			from: source,
			expectedEpisodeCount: episodes,
		)
	}
}

// MARK: - Static Members

extension TVShow {
	/// The title numbers in `text`, which lists them separated by commas, like `2,3,4,5`.
	static func titleNumbers(_ text: String) throws -> [Int] {
		try text.split(separator: ",", omittingEmptySubsequences: false).map { number in
			guard let number = Int(number.trimmingCharacters(in: .whitespaces)), number >= 0 else {
				throw ValidationError("--titles takes title numbers separated by commas, like 2,3,4,5.")
			}

			return number
		}
	}
}
