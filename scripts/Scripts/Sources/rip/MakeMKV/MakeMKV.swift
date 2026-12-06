import CommandKit
import System

/// Runs `makemkvcon`, MakeMKV's command-line tool, on the first disc drive.
struct MakeMKV: Sendable {
	/// The `makemkvcon` to run, which is the one inside MakeMKV's app unless a test passes another.
	var executable: Executable = .path(Self.appExecutablePath)

	/// Reads the disc in the drive and the titles on it that are at least `minimumTitleSeconds` long. Throws
	/// with MakeMKV's messages when it fails.
	func discInfo() async throws -> Disc {
		let result: ExecutionResult<Void, StringOutput<Unicode.UTF8>, DiscardedOutput>
		do {
			result = try await Subprocess.run(
				executable,
				arguments: ["-r", "--minlength=\(Self.minimumTitleSeconds)", "info", "disc:0"],
				output: .string(limit: Self.outputLimit),
				error: .discarded,
			)
		} catch {
			throw RuntimeError("Could not run makemkvcon at \(executable): \(error)")
		}

		let output = result.standardOutput ?? ""
		guard result.terminationStatus.isSuccess else {
			throw RuntimeError(Self.failureMessage(from: output))
		}

		return try Disc(robotOutput: output)
	}
}

// MARK: - Static Members

extension MakeMKV {
	/// The length of the shortest title `rip` asks MakeMKV for, in seconds. Every call passes the same length, so
	/// MakeMKV numbers the titles the same way each time, and the numbers `rip info` shows are the ones `rip` rips.
	static let minimumTitleSeconds = 120

	/// Where MakeMKV's app keeps `makemkvcon`, which isn't on `PATH`.
	private static let appExecutablePath: FilePath = "/Applications/MakeMKV.app/Contents/MacOS/makemkvcon"

	/// The most `makemkvcon` can print, 16 MiB. A Blu-ray's `info` lists every stream of every title, which runs
	/// to hundreds of kilobytes.
	private static let outputLimit = 16_777_216

	/// Where a `MSG` line has the message, among its values.
	private static let messageFieldIndex = 3

	/// The number of MakeMKV's messages a failure shows, counted from the last.
	private static let failureMessageCount = 5

	/// The message for a failed `makemkvcon` run, from the last messages it printed.
	private static func failureMessage(from output: String) -> String {
		// A `MSG` line is `MSG:code,flags,count,message,format,parameters…`.
		let messages = output.split(whereSeparator: \.isNewline)
			.compactMap(RobotLine.init)
			.filter { $0.kind == "MSG" && $0.fields.count > messageFieldIndex }
			.map { "  \($0.fields[messageFieldIndex])" }
			.suffix(failureMessageCount)
		return (["makemkvcon failed."] + messages).joined(separator: "\n")
	}
}
