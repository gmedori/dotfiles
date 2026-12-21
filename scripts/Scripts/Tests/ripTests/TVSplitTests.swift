import ChapterSplitting
import CustomDump
import Foundation
import Testing
import VideoShrinking
@testable import rip

struct `Recorded TV disc info` {
	@Test
	func `reads the episodes' segments from the Pokemon DVD`() throws {
		let disc = try Disc(robotOutput: RecordedOutput.pokemonDVDInfo())
		#expect(disc.name == "Pokemon Season 20 Disc 2")
		let title = try disc.title(0)
		#expect(title.chapterCount == 30)
		let expected = [1 ... 4, 5 ... 8, 9 ... 12, 13 ... 16, 17 ... 20, 21 ... 24, 25 ... 28, 29 ... 29, 30 ... 30]
		expectNoDifference(title.chapterSegments, expected)
	}
}

struct `Split plan` {
	let disc: Disc
	let season: Season
	let library: Library

	init() throws {
		self.disc = try Disc(robotOutput: PokemonDisc.info)
		self.season = try Season(show: "Pokemon", number: 4)
		self.library = try TemporaryLibrary().library
	}

	@Test
	func `splits the longest title, naming the files after the chapters before the first episode`() throws {
		let split = EpisodeSplit(firstChapter: 2, chaptersPerEpisode: 4, episodeCount: 4)
		let plan = try SplitPlan(
			season: season,
			firstEpisode: 1,
			titleNumber: nil,
			split: split,
			disc: disc,
			library: library,
		)
		#expect(plan.title.number == 0)
		expectNoDifference(
			plan.episodeFiles.map(\.intermediateName),
			["output-002.mkv", "output-003.mkv", "output-004.mkv", "output-005.mkv"],
		)
		expectNoDifference(
			plan.episodeFiles.map(\.episodeName),
			["Pokemon - S04E01.mkv", "Pokemon - S04E02.mkv", "Pokemon - S04E03.mkv", "Pokemon - S04E04.mkv"],
		)
		#expect(plan.episodeFile(numbered: 1) == nil)
		#expect(plan.episodeFile(numbered: 2)?.episodeName == "Pokemon - S04E01.mkv")
		#expect(plan.episodeFile(numbered: 5)?.episodeName == "Pokemon - S04E04.mkv")
		#expect(plan.episodeFile(numbered: 6) == nil)
	}

	@Test
	func `refuses an episode that starts past the title's last chapter`() {
		let split = EpisodeSplit(firstChapter: 2, chaptersPerEpisode: 4, episodeCount: 5)
		#expect(throws: (any Error).self) {
			try SplitPlan(season: season, firstEpisode: 1, titleNumber: 0, split: split, disc: disc, library: library)
		}
	}

	@Test
	func `splits off the chapters after the last episode`() throws {
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 3)
		let plan = try SplitPlan(
			season: season,
			firstEpisode: 1,
			titleNumber: 0,
			split: split,
			disc: disc,
			library: library,
		)
		expectNoDifference(plan.split.splitChapters, [1, 5, 9, 13])
		expectNoDifference(plan.leftoverChapters, [13, 14, 15, 16, 17])
	}

	@Test
	func `proposes an episode for each segment with more than one chapter`() throws {
		let plan = try SplitPlan(
			season: season,
			firstEpisode: 1,
			segmentsOf: nil,
			disc: Self.disc(segments: [1 ... 1, 2 ... 5, 6 ... 9, 10 ... 13, 14 ... 17]),
			library: library,
		)
		expectNoDifference(plan.split.episodes, [2 ... 5, 6 ... 9, 10 ... 13, 14 ... 17])
		expectNoDifference(plan.leftoverChapters, [1])
		expectNoDifference(
			plan.episodeFiles.map(\.episodeName),
			["Pokemon - S04E01.mkv", "Pokemon - S04E02.mkv", "Pokemon - S04E03.mkv", "Pokemon - S04E04.mkv"],
		)
	}

	@Test
	func `refuses to propose a split when no segment has more than one chapter`() throws {
		let disc = try Self.disc(segments: [])
		#expect(throws: (any Error).self) {
			try SplitPlan(season: season, firstEpisode: 1, segmentsOf: nil, disc: disc, library: library)
		}
	}

	@Test
	func `refuses to propose episodes shorter than 15 minutes on average`() throws {
		var disc = try Self.disc(segments: [1 ... 4, 5 ... 8, 9 ... 12, 13 ... 17])
		disc.titles[0].duration = SplitPlan.minimumEpisodeLength
		#expect(throws: (any Error).self) {
			try SplitPlan(season: season, firstEpisode: 1, segmentsOf: nil, disc: disc, library: library)
		}
	}

	@Test
	func `refuses a title the disc doesn't have`() {
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 1)
		#expect(throws: (any Error).self) {
			try SplitPlan(season: season, firstEpisode: 1, titleNumber: 4, split: split, disc: disc, library: library)
		}
	}
}

// MARK: - Static Members

extension `Split plan` {
	/// The synthetic Pokemon disc with only its long title, whose chapters are in `segments`.
	static func disc(segments: [ClosedRange<Int>]) throws -> Disc {
		let disc = try Disc(robotOutput: PokemonDisc.info)
		var title = try disc.title(0)
		title.chapterSegments = segments
		return Disc(name: disc.name, titles: [title])
	}
}

struct `TV split ripper` {
	let makemkvcon: StandInMakeMKV
	let library: TemporaryLibrary

	var season: Season {
		get throws {
			try Season(show: "Pokemon", number: 4)
		}
	}

	init() throws {
		self.makemkvcon = try StandInMakeMKV(output: PokemonDisc.info)
		self.library = try TemporaryLibrary()
	}

	@Test
	func `splits the title, files the episodes, and deletes the rest`() async throws {
		let mkvmerge = try StandInMKVMerge()
		let ripper = Ripper(
			makeMKV: makemkvcon.makeMKV,
			library: library.library,
			mkvMerge: MKVMerge(executable: mkvmerge.executable),
		)
		let split = EpisodeSplit(firstChapter: 2, chaptersPerEpisode: 4, episodeCount: 4)
		try await ripper.rip(episodesOf: season, firstEpisode: 1, from: .split(titleNumber: nil, split))

		let expected = [
			"Inbox",
			"Movies",
			"TV Shows",
			"TV Shows/Pokemon",
			"TV Shows/Pokemon/Season 04",
			"TV Shows/Pokemon/Season 04/Pokemon - S04E01.mkv",
			"TV Shows/Pokemon/Season 04/Pokemon - S04E02.mkv",
			"TV Shows/Pokemon/Season 04/Pokemon - S04E03.mkv",
			"TV Shows/Pokemon/Season 04/Pokemon - S04E04.mkv",
		]
		try expectNoDifference(library.contents(), expected)

		let rippedFile = library.library
			.inbox
			.appending(path: "Pokemon Johto League Champions/Pokemon_t00.mkv")
			.path(percentEncoded: false)
		let expectedCalls = ["--gui-mode -o output-%03d.mkv --split chapters:2,6,10,14 \(rippedFile)"]
		try expectNoDifference(mkvmerge.calls(), expectedCalls)
	}

	@Test
	func `keeps the rip and files nothing when mkvmerge fails`() async throws {
		let mkvmerge = try StandInMKVMerge(status: 2)
		let ripper = Ripper(
			makeMKV: makemkvcon.makeMKV,
			library: library.library,
			mkvMerge: MKVMerge(executable: mkvmerge.executable),
		)
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 4)
		await #expect(throws: (any Error).self) {
			try await ripper.rip(episodesOf: season, firstEpisode: 1, from: .split(titleNumber: 0, split))
		}

		let contents = try library.contents()
		#expect(contents.contains("Inbox/Pokemon Johto League Champions/Pokemon_t00.mkv"))
		#expect(!contents.contains { $0.hasPrefix("TV Shows/") })
	}
}

struct `Segment split ripper` {
	let makemkvcon: StandInMakeMKV
	let mkvmerge: StandInMKVMerge
	let library: TemporaryLibrary

	var season: Season {
		get throws {
			try Season(show: "Pokemon", number: 20, name: "Sun & Moon")
		}
	}

	init() throws {
		self.makemkvcon = try StandInMakeMKV(output: RecordedOutput.pokemonDVDInfo())
		self.mkvmerge = try StandInMKVMerge()
		self.library = try TemporaryLibrary()
	}

	/// A ripper that runs the stand-ins and answers `answer` to every question.
	func ripper(answering answer: Bool) -> Ripper {
		Ripper(
			makeMKV: makemkvcon.makeMKV,
			library: library.library,
			mkvMerge: MKVMerge(executable: mkvmerge.executable),
		) { _ in answer }
	}

	@Test
	func `splits the longest title at the title's segments and deletes the leftover chapters`() async throws {
		try await ripper(answering: true).rip(episodesOf: season, firstEpisode: 9, from: .automatic)

		let folder = "TV Shows/Pokemon/Season 20 - Sun & Moon"
		let expected = [
			"Inbox",
			"Movies",
			"TV Shows",
			"TV Shows/Pokemon",
			folder,
			"\(folder)/Pokemon - S20E09.mkv",
			"\(folder)/Pokemon - S20E10.mkv",
			"\(folder)/Pokemon - S20E11.mkv",
			"\(folder)/Pokemon - S20E12.mkv",
			"\(folder)/Pokemon - S20E13.mkv",
			"\(folder)/Pokemon - S20E14.mkv",
			"\(folder)/Pokemon - S20E15.mkv",
		]
		try expectNoDifference(library.contents(), expected)

		let rippedFile = library.library
			.inbox
			.appending(path: "Pokemon Season 20 Disc 2/A1_t00.mkv")
			.path(percentEncoded: false)
		let expectedCalls = ["--gui-mode -o output-%03d.mkv --split chapters:1,5,9,13,17,21,25,29 \(rippedFile)"]
		try expectNoDifference(mkvmerge.calls(), expectedCalls)
		#expect(try makemkvcon.drutilCalls() == ["status", "eject"])
	}

	@Test
	func `rips nothing when the proposed split is turned down`() async throws {
		try await ripper(answering: false).rip(episodesOf: season, firstEpisode: 9, from: .segments(titleNumber: 0))

		#expect(try makemkvcon.calls().allSatisfy { !$0.contains(" mkv ") })
		try expectNoDifference(library.contents(), ["Inbox", "Movies", "TV Shows"])
		#expect(try makemkvcon.drutilCalls().isEmpty)
	}

	@Test
	func `rips nothing when the segments don't make as many episodes as --episodes says`() async throws {
		await #expect(throws: (any Error).self) {
			try await ripper(answering: true)
				.rip(episodesOf: season, firstEpisode: 9, from: .automatic, expectedEpisodeCount: 8)
		}
		#expect(try makemkvcon.calls().allSatisfy { !$0.contains(" mkv ") })
	}
}
