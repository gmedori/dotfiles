import VideoShrinking

extension Ripper {
	/// Rips the movie `name`, written as `Title (Year)`, and files it in the movie's folder. The feature is title
	/// `featureNumber`, or the longest title when it's `nil`, and each of `extras` is ripped beside it. Nothing is
	/// ripped when a file is already where one of the rips would go. The disc is ejected once the rips are filed.
	func rip(movie name: String, featureNumber: Int?, extras: [Extra]) async throws {
		try checkLibrary(has: [library.moviesFolder, library.inbox])
		let disc = try await makeMKV.readDiscShowingProgress()
		let plan = try MoviePlan(
			movie: name,
			disc: disc,
			featureNumber: featureNumber,
			extras: extras,
			library: library,
		)
		try await rip(plan.files, from: disc, into: plan.folder)
		await ejectDisc()
	}
}
