import ArgumentParser

/// Ejects the disc in the drive, the way `rip movie` and `rip tv` do once a rip is filed.
struct Eject: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Ejects the disc in the drive.",
		discussion: """
			Finds the disc's device with `drutil status`, unmounts the disc with \
			`diskutil unmountDisk force`, and ejects the disc with `drutil eject`. The \
			unmount is forced because loginwindow refuses to let a disc unmount while the \
			screen is locked.
			""",
	)

	func run() async throws {
		try await MakeMKV().ejectDisc()
		print("⏏️ Ejected the disc.")
	}
}
