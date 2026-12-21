import CommandKit
import Foundation

/// The command-line tools that read and write video files, from FFmpeg and MKVToolNix.
public struct MediaTools: Sendable {
	/// The `ffmpeg` to run, which is the one on `PATH` unless a test passes another.
	var ffmpeg: Executable = .name("ffmpeg")

	/// The `ffprobe` to run, which is the one on `PATH` unless a test passes another.
	var ffprobe: Executable = .name("ffprobe")

	/// The `mkvpropedit` to run, which is the one on `PATH` unless a test passes another.
	var mkvpropedit: Executable = .name("mkvpropedit")

	/// Reads the streams, chapters, and length of the video at `url`.
	func videoFile(at url: URL) async throws -> VideoFile {
		let path = url.path(percentEncoded: false)
		let result: ExecutionResult<Void, StringOutput<Unicode.UTF8>, StringOutput<Unicode.UTF8>>
		do {
			result = try await Subprocess.run(
				ffprobe,
				arguments: [
					"-v", "error", "-show_streams", "-show_chapters", "-show_format", "-of", "json", path,
				],
				output: .string(limit: Self.outputLimit),
				error: .string(limit: Self.outputLimit),
			)
		} catch {
			throw RuntimeError("Could not run ffprobe. Make sure FFmpeg is installed: \(error)")
		}
		guard result.terminationStatus.isSuccess else {
			throw RuntimeError(Self.failureMessage(
				"ffprobe couldn't read \(path).",
				output: result.standardError ?? "",
			))
		}

		return try VideoFile(url: url, probeOutput: Data((result.standardOutput ?? "").utf8))
	}

	/// Runs `ffmpeg` with `arguments`, and calls `progress` with the seconds of video it has written each time it
	/// reports them. Throws with ffmpeg's messages when it fails.
	func runFFmpeg(_ arguments: [String], progress: (Double) -> Void = { _ in }) async throws {
		let result: ExecutionResult<[String], SequenceOutput, CombinedErrorOutput>
		do {
			// `-progress` prints lines like `out_time_us=1500000`. Errors go to the same place, so a long run that
			// prints many of them can't fill a buffer that nothing reads.
			result = try await Subprocess.run(
				ffmpeg,
				arguments: Arguments(["-v", "error", "-nostdin", "-n", "-progress", "pipe:1"] + arguments),
				input: .none,
				output: .sequence,
				error: .combinedWithOutput,
			) { execution in
				var messages: [String] = []
				for try await line in execution.standardOutput.strings() {
					let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
					if let match = line.wholeMatch(of: #/out_time_us=(\d+)/#), let time = Double(match.1) {
						progress(time / Self.microsecondsPerSecond)
					} else if !line.isEmpty, line.wholeMatch(of: #/\w+=\s*\S*/#) == nil {
						messages.append(line)
						messages = messages.suffix(Self.failureMessageCount)
					}
				}
				return messages
			}
		} catch {
			throw RuntimeError("Could not run ffmpeg. Make sure FFmpeg is installed: \(error)")
		}
		guard result.terminationStatus.isSuccess else {
			throw RuntimeError(
				Self.failureMessage("ffmpeg failed.", output: result.closureOutput.joined(separator: "\n"))
			)
		}
	}

	/// Stores the bit rate and size of each track in the MKV file at `url`, replacing what was copied from the original
	/// file, and attaches the images `covers`. Jellyfin reads the bit rates to decide whether a device can play the
	/// file.
	func finish(_ url: URL, attaching covers: [URL]) async throws {
		try await runMKVPropEdit(
			["--quiet", url.path(percentEncoded: false), "--add-track-statistics-tags"]
				+ covers.flatMap { ["--add-attachment", $0.path(percentEncoded: false)] }
		)
	}

	/// Saves the cover images of `video` in `folder`, and returns the files. Each one is in a folder of its own, since
	/// every cover has the same name.
	func saveCovers(of video: VideoFile, in folder: URL) async throws -> [URL] {
		var files: [URL] = []
		for cover in video.covers {
			let coverFolder = folder.appending(path: String(cover.index), directoryHint: .isDirectory)
			try FileManager.default.createDirectory(at: coverFolder, withIntermediateDirectories: true)
			let file = coverFolder.appending(path: cover.fileName, directoryHint: .notDirectory)
			try await runFFmpeg([
				"-i", video.url.path(percentEncoded: false), "-map", "0:\(cover.index)", "-c", "copy",
				"-frames:v", "1", "-update", "1", file.path(percentEncoded: false),
			])
			files.append(file)
		}
		return files
	}

	/// Throws when `mkvpropedit` can't run. It runs only after a video is compressed, so checking it first keeps hours
	/// of
	/// work from ending in an error.
	func checkMKVPropEdit() async throws {
		try await runMKVPropEdit(["--version"])
	}

	/// Runs `mkvpropedit` with `arguments`. Throws with its messages when it fails.
	private func runMKVPropEdit(_ arguments: [String]) async throws {
		let result: ExecutionResult<Void, StringOutput<Unicode.UTF8>, StringOutput<Unicode.UTF8>>
		do {
			result = try await Subprocess.run(
				mkvpropedit,
				arguments: Arguments(arguments),
				output: .string(limit: Self.outputLimit),
				error: .string(limit: Self.outputLimit),
			)
		} catch {
			throw RuntimeError("Could not run mkvpropedit. Make sure MKVToolNix is installed: \(error)")
		}
		// mkvpropedit exits with 1 when it finishes with warnings. It prints its errors to standard output, and macOS
		// prints to standard error when it can't start it.
		guard result.terminationStatus == .exited(0) || result.terminationStatus == .exited(1) else {
			let output = (result.standardOutput ?? "") + (result.standardError ?? "")
			throw RuntimeError(Self.failureMessage("mkvpropedit, from MKVToolNix, failed.", output: output))
		}
	}
}

// MARK: - Static Members

extension MediaTools {
	/// The most a tool can print, 16 MiB, which is far more than `ffprobe` prints for a file with many tracks.
	private static let outputLimit = 16_777_216

	/// The number of a tool's messages a failure shows, counted from the last.
	private static let failureMessageCount = 5

	/// The number of microseconds in a second, since `ffmpeg` reports its progress in microseconds.
	private static let microsecondsPerSecond = 1_000_000.0

	/// The error text for a failed tool, `headline` followed by the last lines of the tool's `output`.
	private static func failureMessage(_ headline: String, output: String) -> String {
		let messages = output.split(whereSeparator: \.isNewline).suffix(failureMessageCount).map { "  \($0)" }
		return ([headline] + messages).joined(separator: "\n")
	}
}
