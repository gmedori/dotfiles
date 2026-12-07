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

	/// Ejects the disc in the first drive. The disc is unmounted first, and the unmount is forced, because
	/// `loginwindow` refuses to let a disc unmount while the screen is locked. Forcing it is safe, since the disc is
	/// read-only. Throws when there's no disc in the drive, or when `diskutil` or `drutil` fails.
	func ejectDisc() async throws {
		let device = try await discDevice()
		try await runDriveTool(
			diskutil,
			["unmountDisk", "force", device],
			failure: "diskutil couldn't unmount \(device).",
		)
		try await runDriveTool(drutil, ["eject"], failure: "drutil couldn't eject the disc.")
	}
}

// MARK: - Private Helpers

extension MakeMKV {
	/// The device of the disc in the first drive, like `/dev/disk6`, which `drutil status` lists after `Name:`.
	/// Throws when the drive has no disc.
	private func discDevice() async throws -> String {
		let output = try await runDriveTool(drutil, ["status"], failure: "drutil couldn't read the drive's status.")
		guard let match = output.firstMatch(of: #/Name: (?<device>/dev/disk\d+)/#) else {
			throw RuntimeError("There's no disc in the drive.")
		}

		return String(match.device)
	}

	/// Runs `tool`, like `drutil` or `diskutil`, with `arguments`, and returns what it printed. Throws with what it
	/// printed when it fails, or with `failure` when it printed nothing.
	@discardableResult
	private func runDriveTool(_ tool: Executable, _ arguments: [String], failure: String) async throws -> String {
		let result: ExecutionResult<Void, StringOutput<Unicode.UTF8>, StringOutput<Unicode.UTF8>>
		do {
			result = try await Subprocess.run(
				tool,
				arguments: Arguments(arguments),
				output: .string(limit: Self.driveToolOutputLimit),
				error: .string(limit: Self.driveToolOutputLimit),
			)
		} catch {
			throw RuntimeError("Could not run \(tool): \(error)")
		}

		let output = result.standardOutput ?? ""
		guard result.terminationStatus.isSuccess else {
			let message = [result.standardError ?? "", output]
				.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
				.first { !$0.isEmpty }
			throw RuntimeError(message ?? failure)
		}

		return output
	}
}

// MARK: - Static Members

extension MakeMKV {
	/// The command lines `pgrep -f` looks for: MakeMKV's app, and the `makemkvcon guiserver` the app starts to
	/// work with the drive.
	private static let appProcessPattern = "MakeMKV\\.app/Contents/MacOS/MakeMKV|makemkvcon.* guiserver"

	/// The most of what `drutil` or `diskutil` prints that `rip` reads, 64 KiB.
	private static let driveToolOutputLimit = 65536
}
