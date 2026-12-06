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
}
