import ArgumentParser

@main
struct Rip: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "rip",
		abstract: "Reads the disc in the drive with MakeMKV.",
		discussion: """
			`rip` runs `makemkvcon` from MakeMKV's app, at \
			/Applications/MakeMKV.app/Contents/MacOS/makemkvcon, on the first disc drive.
			""",
		subcommands: [Info.self],
	)
}
