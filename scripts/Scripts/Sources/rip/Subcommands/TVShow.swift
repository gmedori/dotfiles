import ArgumentParser
import Foundation

/// Rips a TV disc's episodes and files them in the season's folder in the library.
struct TVShow: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "tv",
		abstract: "Rips a TV disc's episodes into the library.",
		discussion: """
			Each episode is ripped to TV Shows/<show>/Season NN/<show> SNNENN.mkv, numbered \
			from --episode. The show's folder for the season is used whatever its name, and \
			a new one is named with --season-name when the show has none. Titles are ripped \
			into the library's Inbox folder first and moved into place once they're all \
			done. Nothing is ripped when a file is already where one would go.

			Each title is ripped as an episode, in order, unless --titles picks them.

			  rip tv Pokemon --season 4 --episode 1 --titles 2,3,4,5
			""",
	)

	@Argument(help: "The show's name, like \"Pokemon\"")
	var show: String

	@Option(help: "The season's number")
	var season: UInt

	@Option(help: "The name a new folder for the season gets after its number, like \"Johto League Champions\"")
	var seasonName: String?

	@Option(help: "The number of the disc's first episode")
	var episode: UInt

	@Option(
		help: ArgumentHelp(
			"The titles to rip as episodes, in order, as `rip info` numbers them. Defaults to every title.",
			valueName: "numbers",
		),
		transform: Self.titleNumbers,
	)
	var titles: [Int] = []

	@Option(help: "The library's folder, which holds TV Shows and Inbox")
	var library = Library.gyaradosRoot

	func run() async throws {
		let ripper = Ripper(
			makeMKV: MakeMKV(),
			library: Library(root: URL(filePath: library, directoryHint: .isDirectory)),
		)
		try await ripper.rip(
			episodesOf: Season(show: show, number: season, name: seasonName),
			firstEpisode: episode,
			titleNumbers: titles,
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
