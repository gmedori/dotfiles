import CommandKit
import Foundation
import System

extension MakeMKV {
	/// Rips `title` from the disc into `folder`, as the file `title.outputFileName`. Calls `progress` each time
	/// MakeMKV reports how far along it is. Throws with MakeMKV's messages when the rip fails or makes no file.
	func rip(_ title: Disc.Title, into folder: URL, progress: (Progress) -> Void) async throws -> URL {
		let result: ExecutionResult<[String], SequenceOutput, DiscardedOutput>
		do {
			result = try await Subprocess.run(
				executable,
				arguments: [
					"-r",
					"--minlength=\(Self.minimumTitleSeconds)",
					"--progress=-same",
					"mkv",
					"disc:0",
					String(title.number),
					folder.path(percentEncoded: false),
				],
				input: .none,
				output: .sequence,
				error: .discarded,
			) { execution in
				var messages: [String] = []
				var operation: String? = nil
				for try await line in execution.standardOutput.strings() {
					guard let line = RobotLine(line) else { continue }

					switch line.kind {
						case "PRGT":
							// A `PRGT` line is `PRGT:code,id,name`, and starts an operation whose progress starts at 0.
							operation = line.fields.last
						case "PRGV":
							// A `PRGV` line is `PRGV:current,total,max`, and `total` is the operation's progress.
							guard
								line.fields.count == Self.progressFieldCount,
								let total = Double(line.fields[1]),
								let maximum = line.fields.last.flatMap(Double.init),
								maximum > 0
							else {
								continue
							}

							progress(Progress(operation: operation, fraction: total / maximum))
						case "MSG":
							if let message = Self.message(in: line) {
								messages.append(message)
							}
						default:
							continue
					}
				}
				return messages
			}
		} catch {
			throw RuntimeError("Could not run makemkvcon at \(executable): \(error)")
		}

		let file = folder.appending(path: title.outputFileName, directoryHint: .notDirectory)
		guard
			result.terminationStatus.isSuccess,
			FileManager.default.fileExists(atPath: file.path(percentEncoded: false))
		else {
			let headline = "makemkvcon failed to rip title \(title.number)."
			throw RuntimeError(Self.failureMessage(headline, messages: result.closureOutput))
		}

		return file
	}
}

// MARK: - Supporting Types

extension MakeMKV {
	/// How far along MakeMKV is in what it's doing, which before a rip includes reading the disc again.
	struct Progress: Hashable, Sendable {
		/// What MakeMKV is doing, like "Saving to MKV file", or `nil` before it says.
		var operation: String? = nil

		/// The fraction of the operation that's done, from 0 to 1.
		var fraction: Double
	}
}

// MARK: - Static Members

extension MakeMKV {
	/// The number of values on a `PRGV` line.
	private static let progressFieldCount = 3
}
