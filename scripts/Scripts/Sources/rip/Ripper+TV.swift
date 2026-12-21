import ChapterSplitting
import CommandKit
import Foundation
import VideoShrinking

extension Ripper {
	/// Rips the episodes of `season` from the disc, numbered from `firstEpisode`, and files them in the season's
	/// folder. `source` says where on the disc the episodes are. Throws when the disc's episodes don't number
	/// `expectedEpisodeCount`, when it isn't `nil`. Nothing is ripped when a file is already where one of the
	/// episodes would go, or when the user turns down a split proposed from a title's segments. The disc is ejected
	/// once the episodes are filed, and then each episode gets a compressed copy when the ripper has a shrinker.
	func rip(
		episodesOf season: Season,
		firstEpisode: UInt,
		from source: EpisodeSource,
		expectedEpisodeCount: UInt? = nil,
	) async throws {
		try checkLibrary(has: [library.tvShowsFolder, library.inbox])
		let disc = try await makeMKV.readDiscShowingProgress()
		try await rip(
			episodesOf: season,
			firstEpisode: firstEpisode,
			from: source,
			on: disc,
			expectedEpisodeCount: expectedEpisodeCount,
		)
	}
}

// MARK: - Supporting Types

extension Ripper {
	/// Where `rip tv` finds the episodes on a disc.
	enum EpisodeSource: Hashable, Sendable {
		/// Each episode is a title of its own, in the order given, or every title in order when the list is empty.
		case titles([Int])

		/// The episodes are in one title, or the longest when the number is `nil`, split at the chapters given.
		case split(titleNumber: Int?, EpisodeSplit)

		/// The episodes are in one title, or the longest when the number is `nil`, split at the title's segments
		/// once the user agrees to the proposed split.
		case segments(titleNumber: Int?)

		/// The episodes are in the longest title's segments, when those segments make more than one episode, and
		/// are every title otherwise.
		case automatic
	}
}

// MARK: - Private Helpers

extension Ripper {
	/// Rips the episodes of `season` from `disc`, as `rip(episodesOf:firstEpisode:from:expectedEpisodeCount:)`
	/// describes.
	private func rip(
		episodesOf season: Season,
		firstEpisode: UInt,
		from source: EpisodeSource,
		on disc: Disc,
		expectedEpisodeCount: UInt?,
	) async throws {
		switch source {
			case let .titles(titleNumbers):
				let plan = try EpisodePlan(
					season: season,
					firstEpisode: firstEpisode,
					titleNumbers: titleNumbers,
					disc: disc,
					library: library,
				)
				try Self.checkEpisodeCount(plan.files.count, expected: expectedEpisodeCount)
				try await rip(plan.files, from: disc, into: plan.folder)
				await ejectDisc()
				try await shrinkCopies(
					of: plan.files.map { plan.folder.appending(path: $0.fileName, directoryHint: .notDirectory) },
					season: season,
					firstEpisode: firstEpisode,
				)
			case let .split(titleNumber, split):
				let plan = try SplitPlan(
					season: season,
					firstEpisode: firstEpisode,
					titleNumber: titleNumber,
					split: split,
					disc: disc,
					library: library,
				)
				try Self.checkEpisodeCount(plan.episodeFiles.count, expected: expectedEpisodeCount)
				try await rip(plan, from: disc)
				await ejectDisc()
				try await shrinkCopies(of: destinations(of: plan), season: season, firstEpisode: firstEpisode)
			case let .segments(titleNumber):
				let plan = try SplitPlan(
					season: season,
					firstEpisode: firstEpisode,
					segmentsOf: titleNumber,
					disc: disc,
					library: library,
				)
				try Self.checkEpisodeCount(plan.episodeFiles.count, expected: expectedEpisodeCount)
				try checkDestinations(destinations(of: plan))
				Self.showProposal(plan)
				guard confirm("Rip and split title \(plan.title.number)?") else {
					print("Nothing was ripped.")
					return
				}

				try await rip(plan, from: disc)
				await ejectDisc()
				try await shrinkCopies(of: destinations(of: plan), season: season, firstEpisode: firstEpisode)
			case .automatic:
				let segmentEpisodeCount = disc.longestTitle.map { SplitPlan.episodeChapters(in: $0).count } ?? 0
				try await rip(
					episodesOf: season,
					firstEpisode: firstEpisode,
					from: segmentEpisodeCount > 1 ? .segments(titleNumber: nil) : .titles([]),
					on: disc,
					expectedEpisodeCount: expectedEpisodeCount,
				)
		}
	}

	/// Makes compressed copies of `files`, the episodes of `season` numbered from `firstEpisode`, when `rip` was asked
	/// for them.
	private func shrinkCopies(of files: [URL], season: Season, firstEpisode: UInt) async throws {
		let lastEpisode = firstEpisode + UInt(files.count) - 1
		try await shrinkCopies(
			of: files,
			retryArguments: "\"\(season.show)\" --season \(season.number) --episodes \(firstEpisode)-\(lastEpisode)",
		)
	}

	/// Rips the title `plan` splits, splits the title into episodes at the plan's chapters, and files the episodes
	/// in the season's folder. The rip of the whole title and the files of chapters outside the episodes are
	/// deleted.
	private func rip(_ plan: SplitPlan, from disc: Disc) async throws {
		let destinations = destinations(of: plan)
		try checkDestinations(destinations)
		let staging = try makeStagingFolder(for: disc)

		let episodeCount = "\(plan.episodeFiles.count) \(plan.episodeFiles.count == 1 ? "episode" : "episodes")"
		let rippedFile = try await rip(plan.title, into: staging, purpose: "to split into \(episodeCount)")

		print("✂️ Splitting title \(plan.title.number) into \(episodeCount)")
		var writingFileNumber: UInt = 1
		let warnings = try await mkvMerge.split(rippedFile, at: plan.split, in: staging) { progress in
			if progress.fileNumber != writingFileNumber {
				// mkvmerge starts the next file only once it has written the one before.
				Self.showWrittenFile(writingFileNumber, of: plan)
				writingFileNumber = progress.fileNumber
			}
			let fileDescription = plan.episodeFile(numbered: progress.fileNumber)?.episodeName
				?? "Chapters outside the episodes"
			Self.showProgress("  ⏳ \(fileDescription)", status: "\(Self.percentage(progress.fraction)) of the split")
		}
		Self.showWrittenFile(writingFileNumber, of: plan)
		for warning in warnings {
			print("⚠️ mkvmerge: \(warning)".colorized(foreground: .yellow))
		}

		let splitFiles = plan.episodeFiles.map { file in
			staging.appending(path: file.intermediateName, directoryHint: .notDirectory)
		}
		guard splitFiles.allSatisfy({ FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }) else {
			throw RuntimeError(
				"mkvmerge didn't make every episode from \(rippedFile.path(percentEncoded: false)). The rip is still there."
			)
		}

		try file(splitFiles, as: destinations, in: plan.folder)
		try FileManager.default.removeItem(at: rippedFile)
		for name in plan.split.nonEpisodeFileNames {
			let leftoverFile = staging.appending(path: name, directoryHint: .notDirectory)
			if FileManager.default.fileExists(atPath: leftoverFile.path(percentEncoded: false)) {
				try FileManager.default.removeItem(at: leftoverFile)
			}
		}
		try removeStagingFolder(staging)
	}

	/// Where each episode of `plan` goes in the library, in order.
	private func destinations(of plan: SplitPlan) -> [URL] {
		plan.episodeFiles.map { file in
			plan.folder.appending(path: file.episodeName, directoryHint: .notDirectory)
		}
	}

	/// Throws when `count`, the number of episodes `rip` would make, isn't `expected`, the number the user gave.
	private static func checkEpisodeCount(_ count: Int, expected: UInt?) throws {
		guard let expected, count != expected else { return }

		throw RuntimeError(
			"The disc would make \(count) \(count == 1 ? "episode" : "episodes"), but --episodes says \(expected)."
		)
	}

	/// Prints the episodes `plan` proposes, with the chapters in each, and the chapters the plan leaves out.
	private static func showProposal(_ plan: SplitPlan) {
		let duration = plan.title.duration.formatted(.time(pattern: .hourMinuteSecond))
		let episodeCount = "\(plan.episodeFiles.count) \(plan.episodeFiles.count == 1 ? "episode" : "episodes")"
		print("✂️ Title \(plan.title.number) (\(duration)) splits into \(episodeCount) at the following segments:")
		for (file, chapters) in zip(plan.episodeFiles, plan.split.episodes) {
			print("  \(file.episodeName, foreground: .cyan)  \(chapterDescription(chapters))")
		}
		let leftovers = plan.leftoverChapters
		if !leftovers.isEmpty {
			let list = leftovers.map(String.init(_:)).formatted(.list(type: .and))
			let chapters = leftovers.count == 1 ? "Chapter \(list) isn't" : "Chapters \(list) aren't"
			print("  \(chapters) in an episode, so the split leaves out those chapters.")
		}
	}

	/// Replaces the current line with a line for file `fileNumber` of `plan`, once mkvmerge has written the file.
	/// Clears the line, and shows nothing in its place, when the file isn't an episode.
	private static func showWrittenFile(_ fileNumber: UInt, of plan: SplitPlan) {
		Terminal.clearLine()
		guard
			let episodeFile = plan.episodeFile(numbered: fileNumber),
			let index = plan.episodeFiles.firstIndex(of: episodeFile)
		else {
			return
		}

		let chapters = chapterDescription(plan.split.episodes[index])
		print("  ✅ \(episodeFile.episodeName)  \(chapters)".colorized(foreground: .green))
	}

	/// `chapters` written out, like "chapters 1-4", or "chapter 5" for one chapter.
	private static func chapterDescription(_ chapters: ClosedRange<UInt>) -> String {
		chapters.count == 1
			? "chapter \(chapters.lowerBound)"
			: "chapters \(chapters.lowerBound)-\(chapters.upperBound)"
	}
}
