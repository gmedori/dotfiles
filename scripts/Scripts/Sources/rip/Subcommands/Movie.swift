import ArgumentParser
import Foundation
import VideoShrinking

/// Rips a movie's feature, and any extras named, and files them in the movie's folder in the library.
struct Movie: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Rips a movie into the library.",
		discussion: """
			The feature is ripped to Movies/<name>/<name>.mkv, and each extra beside the \
			feature, named with the suffix Jellyfin reads for the extra's kind. Titles are \
			ripped into the library's Inbox folder first and moved into place once every \
			title is done. Nothing is ripped when a file is already where a rip would go.

			  rip movie "How to Train Your Dragon (2010)" --extra "5:featurette:How to Draw a Dragon"
			""",
	)

	@Argument(help: "The movie's title and year, like \"Trolls (2016)\"")
	var name: String

	@Option(help: "The number `rip info` shows for the title to rip as the feature. Defaults to the longest title.")
	var title: Int?

	@Option(
		name: .customLong("extra"),
		help: ArgumentHelp(
			"""
			A title to rip as an extra, with the extra's kind and the name Jellyfin shows. An extra without a \
			name is named for the title's number. Kinds: \(Extra.Kind.allCases.map(\.rawValue).joined(separator: ", ")).
			""",
			valueName: "number:kind[:name]",
		),
	)
	var extras: [Extra] = []

	@Flag(help: "Make a compressed copy of the feature once it's filed, as `shrink` does.")
	var shrink = false

	@Option(help: "The library's folder, which holds Movies and Inbox")
	var library = Library.gyaradosRoot

	func run() async throws {
		let library = Library(root: URL(filePath: library, directoryHint: .isDirectory))
		let ripper = Ripper(
			makeMKV: MakeMKV(),
			library: library,
			shrinker: shrink ? VideoShrinker(library: library) : nil,
		)
		try await ripper.rip(movie: name, featureNumber: title, extras: extras)
	}
}
