import ChapterSplitting
import CommandKit
import Foundation
import System

extension Ripper {
	/// Rips titles `titleNumbers` as episodes of `season`, numbered from `firstEpisode`, and files them in the
	/// season's folder. Every title is ripped, in order, when `titleNumbers` is empty. Nothing is ripped when a file
	/// is already where one of the episodes would go.
	func rip(episodesOf season: Season, firstEpisode: UInt, titleNumbers: [Int]) async throws {
		try checkLibrary(has: [library.tvShowsFolder, library.inbox])
		let disc = try await makeMKV.readDiscShowingProgress()
		let plan = try EpisodePlan(
			season: season,
			firstEpisode: firstEpisode,
			titleNumbers: titleNumbers,
			disc: disc,
			library: library,
		)
		try await rip(plan.files, from: disc, into: plan.folder)
	}

	/// Rips title `titleNumber`, or the longest title when it's `nil`, splits it into episodes of `season` at the
	/// chapters `split` gives, numbered from `firstEpisode`, and files them in the season's folder. The rip of the
	/// whole title and any chapters before the first episode are deleted. Nothing is ripped when a file is already
	/// where one of the episodes would go.
	func rip(
		episodesOf season: Season,
		firstEpisode: UInt,
		splitting titleNumber: Int?,
		at split: EpisodeSplit,
	) async throws {
		try checkLibrary(has: [library.tvShowsFolder, library.inbox])
		let disc = try await makeMKV.readDiscShowingProgress()
		let plan = try SplitPlan(
			season: season,
			firstEpisode: firstEpisode,
			titleNumber: titleNumber,
			split: split,
			disc: disc,
			library: library,
		)
		let destinations = plan.episodeFiles.map { file in
			plan.folder.appending(path: file.episodeName, directoryHint: .notDirectory)
		}
		try checkDestinations(destinations)
		let staging = try makeStagingFolder(for: disc)

		let episodeCount = plan.episodeFiles.count
		let rippedFile = try await rip(
			plan.title,
			into: staging,
			purpose: "to split into \(episodeCount) \(episodeCount == 1 ? "episode" : "episodes")",
		)
		print("Splitting it at chapters \(plan.split.chapterList)")
		let succeeded = try await plan.split.split(
			fileAtPath: rippedFile.path(percentEncoded: false),
			in: FilePath(staging.path(percentEncoded: false)),
			mkvmerge: mkvmerge,
		)
		let splitFiles = plan.episodeFiles.map { file in
			staging.appending(path: file.intermediateName, directoryHint: .notDirectory)
		}
		guard
			succeeded,
			splitFiles.allSatisfy({ FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) })
		else {
			throw RuntimeError(
				"mkvmerge failed to split \(rippedFile.path(percentEncoded: false)). The rip is still there."
			)
		}

		try file(splitFiles, as: destinations, in: plan.folder)
		try FileManager.default.removeItem(at: rippedFile)
		if let leadingFileName = plan.split.leadingFileName {
			let leadingFile = staging.appending(path: leadingFileName, directoryHint: .notDirectory)
			if FileManager.default.fileExists(atPath: leadingFile.path(percentEncoded: false)) {
				try FileManager.default.removeItem(at: leadingFile)
			}
		}
		try removeStagingFolder(staging)
	}
}
