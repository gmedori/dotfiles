import ArgumentParser
import Foundation

/// Rips a movie's feature, and any extras named, and files them in the movie's folder in the library.
struct Movie: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Rips a movie into the library.",
		discussion: """
			The feature is ripped to Movies/<name>/<name>.mkv, and each extra beside it, \
			named with the suffix Jellyfin reads for its kind. Titles are ripped into the \
			library's Inbox folder first and moved into place once they're all done. \
			Nothing is ripped when a file is already where one would go.

			  rip movie "How to Train Your Dragon (2010)" --extra "5:featurette:How to Draw a Dragon"
			""",
	)

	@Argument(help: "The movie's title and year, like \"Trolls (2016)\"")
	var name: String

	@Option(help: "The title to rip as the feature, as `rip info` numbers it. Defaults to the longest title.")
	var title: Int?

	@Option(
		name: .customLong("extra"),
		help: ArgumentHelp(
			"""
			A title to rip as an extra, with the kind of extra it is and the name Jellyfin shows for it. Without \
			a name, it's named for its title number. Kinds: \(Extra.Kind.allCases.map(\.rawValue).joined(separator: ", ")).
			""",
			valueName: "number:kind[:name]",
		),
	)
	var extras: [Extra] = []

	@Option(help: "The library's folder, which holds Movies and Inbox")
	var library = Library.gyaradosRoot

	func run() async throws {
		let ripper = MovieRipper(
			makeMKV: MakeMKV(),
			library: Library(root: URL(filePath: library, directoryHint: .isDirectory)),
		)
		try await ripper.rip(movie: name, featureNumber: title, extras: extras)
	}
}
