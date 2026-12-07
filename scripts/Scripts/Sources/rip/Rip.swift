import ArgumentParser

@main
struct Rip: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "rip",
		abstract: "Rips discs with MakeMKV into the Jellyfin library.",
		discussion: """
			`rip` runs `makemkvcon` from MakeMKV's app, at \
			/Applications/MakeMKV.app/Contents/MacOS/makemkvcon, on the first disc drive.
			""",
		subcommands: [Info.self, Movie.self, TVShow.self, Eject.self],
	)
}
