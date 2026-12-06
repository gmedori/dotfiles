import ChapterSplitting
import CommandKit
import Foundation
import System

/// Runs mkvmerge, from MKVToolNix, to split a ripped title into episodes.
struct MKVMerge: Sendable {
	/// The mkvmerge to run, which is the one on `PATH` unless a test passes another.
	var executable: Executable = .name("mkvmerge")

	/// Splits `file` into the files `split` makes, in `folder`. Calls `progress` each time mkvmerge reports how far
	/// along the split is or starts writing the next file. Throws with mkvmerge's warnings and errors when it fails.
	func split(_ file: URL, at split: EpisodeSplit, in folder: URL, progress: (Progress) -> Void) async throws {
		let result: ExecutionResult<[String], SequenceOutput, DiscardedOutput>
		do {
			// `--gui-mode` makes mkvmerge mark the lines a program reads, like `#GUI#progress 45%`, so the rest
			// of what it prints can be left out.
			result = try await Subprocess.run(
				executable,
				arguments: Arguments(
					["--gui-mode"] + split.mkvmergeArguments(forFileAtPath: file.path(percentEncoded: false))
				),
				workingDirectory: FilePath(folder.path(percentEncoded: false)),
				input: .none,
				output: .sequence,
				error: .discarded,
			) { execution in
				var messages: [String] = []
				var current = Progress(fileNumber: 1, fraction: 0)
				for try await line in execution.standardOutput.strings() {
					if let match = line.wholeMatch(of: Self.progressPattern), let percent = Double(match.percent) {
						current.fraction = percent / Self.percentScale
						progress(current)
					} else if line.wholeMatch(of: Self.nextFilePattern) != nil {
						current.fileNumber += 1
						progress(current)
					} else if let message = line.wholeMatch(of: Self.messagePattern)?.message {
						messages.append(String(message))
					}
				}
				return messages
			}
		} catch {
			throw RuntimeError("Could not run mkvmerge at \(executable): \(error)")
		}

		guard result.terminationStatus.isSuccess else {
			let headline = "mkvmerge couldn't split \(file.path(percentEncoded: false)). The rip is still there."
			let messages = result.closureOutput.suffix(Self.failureMessageCount).map { "  \($0)" }
			throw RuntimeError(([headline] + messages).joined(separator: "\n"))
		}
	}
}

// MARK: - Supporting Types

extension MKVMerge {
	/// How far along mkvmerge is in a split, and which file it's writing.
	struct Progress: Hashable, Sendable {
		/// The number of the file mkvmerge is writing, counted from 1, as mkvmerge numbers the files it splits into.
		var fileNumber: UInt

		/// The fraction of the whole split that's done, from 0 to 1.
		var fraction: Double
	}
}

// MARK: - Static Members

extension MKVMerge {
	/// The number a percentage is divided by to make a fraction.
	private static let percentScale = 100.0

	/// The number of mkvmerge's warnings and errors a failure shows, counted from the last.
	private static let failureMessageCount = 5

	/// A line where mkvmerge says how far along it is, like `#GUI#progress 45%`.
	private static var progressPattern: Regex<(Substring, percent: Substring)> {
		#/#GUI#progress (?<percent>\d+)%/#
	}

	/// A line where mkvmerge says it's about to start writing the next file, like
	/// `#GUI#splitting_before_timestamp 00:21:20.078000000`.
	private static var nextFilePattern: Regex<Substring> {
		#/#GUI#splitting_before_timestamp .+/#
	}

	/// A line with one of mkvmerge's warnings or errors, like `#GUI#error The file … could not be opened`.
	private static var messagePattern: Regex<(Substring, message: Substring)> {
		#/#GUI#(?:warning|error) (?<message>.+)/#
	}
}
