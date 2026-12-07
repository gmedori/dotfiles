import CommandKit
import Foundation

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

	/// Ejects the disc in the first drive. Throws when `drutil` fails.
	func ejectDisc() async throws {
		let result: ExecutionResult<Void, DiscardedOutput, StringOutput<Unicode.UTF8>>
		do {
			result = try await Subprocess.run(
				drutil,
				arguments: ["eject"],
				output: .discarded,
				error: .string(limit: Self.drutilErrorLimit),
			)
		} catch {
			throw RuntimeError("Could not run drutil at \(drutil): \(error)")
		}

		guard result.terminationStatus.isSuccess else {
			let message = result.standardError?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
			throw RuntimeError(message.isEmpty ? "drutil couldn't eject the disc." : message)
		}
	}
}

// MARK: - Static Members

extension MakeMKV {
	/// The command lines `pgrep -f` looks for: MakeMKV's app, and the `makemkvcon guiserver` the app starts to
	/// work with the drive.
	private static let appProcessPattern = "MakeMKV\\.app/Contents/MacOS/MakeMKV|makemkvcon.* guiserver"

	/// The most of what `drutil` prints to standard error that an error shows, 64 KiB.
	private static let drutilErrorLimit = 65536
}
