import CommandKit

extension MakeMKV {
	/// Throws when MakeMKV's app is open. The app's `makemkvcon guiserver` holds the drive, so a rip or a read of the
	/// disc can't run alongside it.
	func checkAppIsClosed() async throws {
		let result: ExecutionResult<Void, DiscardedOutput, DiscardedOutput>
		do {
			result = try await Subprocess.run(
				pgrep,
				arguments: ["-f", Self.appProcessPattern],
				output: .discarded,
				error: .discarded,
			)
		} catch {
			throw RuntimeError("Could not run pgrep at \(pgrep): \(error)")
		}

		// pgrep exits with 0 when a process matches, 1 when none does, and higher when it fails.
		switch result.terminationStatus {
			case .exited(1):
				return
			case .exited(0):
				throw RuntimeError("MakeMKV's app is open and holds the drive. Quit MakeMKV, then run rip again.")
			default:
				throw RuntimeError("pgrep couldn't check whether MakeMKV's app is open.")
		}
	}
}

// MARK: - Static Members

extension MakeMKV {
	/// The command lines `pgrep -f` looks for: MakeMKV's app, and the `makemkvcon guiserver` the app starts to
	/// work with the drive.
	private static let appProcessPattern = "MakeMKV\\.app/Contents/MacOS/MakeMKV|makemkvcon.* guiserver"
}
