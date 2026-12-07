import CommandKit
import System

/// Runs `makemkvcon`, MakeMKV's command-line tool, on the first disc drive, along with the system tools that check
/// for MakeMKV's app and unmount and eject the disc.
struct MakeMKV: Sendable {
	/// The `makemkvcon` to run, which is the one inside MakeMKV's app unless a test passes another.
	var executable: Executable = .path(Self.appExecutablePath)

	/// The `pgrep` that looks for MakeMKV's app, which is the system's unless a test passes another.
	var pgrep: Executable = .path("/usr/bin/pgrep")

	/// The `drutil` that ejects the disc, which is the system's unless a test passes another.
	var drutil: Executable = .path("/usr/bin/drutil")

	/// The `diskutil` that unmounts the disc before it's ejected, which is the system's unless a test passes another.
	var diskutil: Executable = .path("/usr/sbin/diskutil")

	/// Reads the disc in the drive and the titles on it that are at least `minimumTitleSeconds` long. Throws
	/// with MakeMKV's messages when it fails, and without reading the disc while MakeMKV's app is open.
	func discInfo() async throws -> Disc {
		try await checkAppIsClosed()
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
			let messages = output.split(whereSeparator: \.isNewline)
				.compactMap(RobotLine.init)
				.compactMap(Self.message(in:))
			throw RuntimeError(Self.failureMessage("makemkvcon failed.", messages: messages))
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

	/// The message on a `MSG` line, or `nil` when `line` doesn't have one.
	static func message(in line: RobotLine) -> String? {
		// A `MSG` line is `MSG:code,flags,count,message,format,parameters…`.
		guard line.kind == "MSG", line.fields.count > messageFieldIndex else { return nil }

		return line.fields[messageFieldIndex]
	}

	/// The error text for a failed `makemkvcon` run, `headline` followed by the last of MakeMKV's `messages`.
	static func failureMessage(_ headline: String, messages: [String]) -> String {
		([headline] + messages.suffix(failureMessageCount).map { "  \($0)" }).joined(separator: "\n")
	}
}
