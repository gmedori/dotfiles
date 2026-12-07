import ArgumentParser
import ChapterSplitting
import Escape
import Foundation

@main
struct ChapterSplitter: AsyncParsableCommand {
	@Option(
		name: [.short, .customLong("input")],
		help: "The input MKV file to split",
	)
	var inputFile: String

	@Option(
		name: [.short, .customLong("output")],
		help: "The format of the output files; use %n to indicate where to place the number",
	)
	var outputFileFormat: String

	@Option(
		name: .shortAndLong,
		help: "The chapter number to begin splitting on, 1-indexed; any chapters before this are ignored",
	)
	var firstChapter: UInt

	@Option(
		name: [.customShort("s"), .customLong("step")],
		help: "The number of chapters to include in each video",
	)
	var chapterStep: UInt

	@Option(
		name: .shortAndLong,
		help: "The number of videos/episodes to make",
	)
	var numberOfEpisodes: UInt

	@Option(
		name: [.customShort("e"), .long],
		help: "The episode number to start with when labeling the output files",
	)
	var startingEpisodeNumber: UInt

	/// The split the options describe.
	private var split: EpisodeSplit {
		EpisodeSplit(firstChapter: firstChapter, chaptersPerEpisode: chapterStep, episodeCount: numberOfEpisodes)
	}

	func validate() throws {
		guard chapterStep > 0 else {
			throw ValidationError("--step has to be at least 1.")
		}
	}

	func run() async throws {
		guard FileManager.default.fileExists(atPath: inputFile) else {
			print("Could not find file: \(inputFile)".colorized(foreground: .red))
			Self.exit(withError: ExitCode.failure)
		}

		print("Splitting input file on the following chapters: \(split.chapterList, foreground: .cyan)")

		print("Running mkvmerge...")
		guard try await split.split(fileAtPath: inputFile) else {
			print("❌ Failed to split file with mkvmerge".colorized(foreground: .red))
			Self.exit(withError: ExitCode.failure)
		}

		print("✅ Successfully ran mkvmerge; renaming intermediate files...".colorized(foreground: .green))

		var renameFailures: [RenameFailure] = []
		let files = split.episodeFiles(startingAt: startingEpisodeNumber, namedBy: EpisodeNameFormat(outputFileFormat))
		for file in files {
			Terminal.echo("Renaming \(file.intermediateName) to \(file.episodeName)... ")
			do {
				try FileManager.default.moveItem(atPath: file.intermediateName, toPath: file.episodeName)
				print("✅")
			} catch {
				renameFailures.append(RenameFailure(file: file, error: error))
				print("❌")
			}
		}

		guard renameFailures.isEmpty else {
			for failure in renameFailures {
				let file = failure.file
				print(
					"❌ Failed to rename \(file.intermediateName) to \(file.episodeName): \(String(describing: failure.error))"
				)
			}
			Self.exit(withError: ExitCode.failure)
		}

		print("✅ Successfully renamed all files".colorized(foreground: .green))
	}
}

// MARK: - Supporting Types

extension ChapterSplitter {
	/// A file from mkvmerge that couldn't be renamed for its episode.
	struct RenameFailure {
		/// The file, with the name mkvmerge gave it and the name it should have had.
		var file: EpisodeSplit.EpisodeFile
		/// Why the rename failed.
		var error: any Error
	}
}
