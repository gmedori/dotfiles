import CommandKit
import Darwin
import Foundation

/// A question for the user about which of a video's audio tracks to keep.
struct TrackQuestion: Hashable, Sendable {
	/// The name of the video's file.
	var fileName: String

	/// Why the user has to choose, as a full sentence.
	var reason: String

	/// The tracks to choose from.
	var tracks: [HeardTrack]

	/// The question, with a line for each track and what's said on it.
	var text: String {
		(["🎧 Which audio tracks of \(fileName) should the copy have? \(reason)"] + tracks.map(Self.line(for:)))
			.joined(separator: "\n")
	}
}

// MARK: - Static Members

extension VideoShrinker {
	/// The number a fraction is multiplied by to make a percentage.
	static let percentScale = 100.0

	/// Asks `question` on the terminal until the answer is a list of the tracks' numbers, and returns the numbers.
	/// Throws when there's no terminal to ask on.
	static func askOnTerminal(_ question: TrackQuestion) throws -> [Int] {
		guard isatty(STDIN_FILENO) == 1 else {
			throw RuntimeError(
				"\(question.text)\nThere's no terminal to ask on. Pass the numbers of the tracks to keep with --audio."
			)
		}

		print(question.text)
		while true {
			Terminal.echo("The numbers to keep, separated by commas: ")
			fflush(stdout)
			guard let answer = readLine() else {
				throw RuntimeError("No tracks were chosen, so nothing was compressed.")
			}

			let numbers = answer.split { $0 == "," || $0.isWhitespace }.map { Int($0) }
			let choices = numbers.compactMap(\.self)
			if
				!choices.isEmpty,
				choices.count == numbers.count,
				choices.allSatisfy({ choice in question.tracks.contains { $0.track.index == choice } })
			{
				return choices
			}
		}
	}

	/// Prints the audio tracks that the copy `plan` describes will have, and the ones it won't.
	static func show(_ plan: ShrinkPlan) {
		print("🎧 \(plan.source.url.lastPathComponent, foreground: .cyan)")
		for keptTrack in plan.audio.keptTracks {
			let notes = [
				keptTrack.isConverted ? "converted to AC3" : nil,
				keptTrack.isDefault ? "default" : nil,
			].compactMap(\.self)
			let suffix = notes.isEmpty ? "" : " (\(notes.joined(separator: ", ")))"
			print("  Keeping track \(keptTrack.track.index), \(keptTrack.track.summary)\(suffix)")
		}
		for droppedTrack in plan.audio.droppedTracks {
			print(
				"  Leaving out track \(droppedTrack.track.index), \(droppedTrack.track.summary) (\(droppedTrack.reason))"
			)
		}
	}

	/// Replaces the current line with `status`.
	static func showStatus(_ status: String) {
		Terminal.clearLine()
		Terminal.echo(status)
		fflush(stdout)
	}

	/// Whether there's a file at `url`.
	static func fileExists(_ url: URL) -> Bool {
		FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
	}

	/// The size of the file at `url`, like "1.2 GB".
	static func formattedSize(of url: URL) -> String {
		// Ignoring the error here means a file whose size can't be read shows as zero, after it's already been made.
		let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
		return Int64(size ?? 0).formatted(.byteCount(style: .file))
	}
}

// MARK: - Private Helpers

extension TrackQuestion {
	/// The most characters of a quote that a track's line shows.
	private static let quoteLength = 90

	/// The line that describes `heardTrack`.
	private static func line(for heardTrack: HeardTrack) -> String {
		let finding = switch heardTrack.finding {
			case let .kind(kind): kind.name
			case .otherLanguage: "another language"
			case .unknown: "unclear"
		}
		let quote = heardTrack.quote.map { " “\($0.prefix(quoteLength))…”" } ?? ""
		return "  \(heardTrack.track.index): \(heardTrack.track.summary) (\(finding))\(quote)"
	}
}
