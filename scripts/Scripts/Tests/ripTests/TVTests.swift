import ArgumentParser
import ChapterSplitting
import CustomDump
import Foundation
import Testing
@testable import rip

/// A Pokemon DVD with every episode in one long title, then each episode in its own title.
enum PokemonDisc {
	/// What `makemkvcon -r --minlength=120 info disc:0` prints for the disc, without its messages.
	static let info = """
		CINFO:2,0,"Pokemon Johto League Champions"
		TINFO:0,8,0,"17"
		TINFO:0,9,0,"1:28:30"
		TINFO:0,11,0,"4294967296"
		TINFO:0,27,0,"Pokemon_t00.mkv"
		TINFO:1,8,0,"4"
		TINFO:1,9,0,"0:22:00"
		TINFO:1,11,0,"1073741824"
		TINFO:1,27,0,"Pokemon_t01.mkv"
		TINFO:2,8,0,"4"
		TINFO:2,9,0,"0:22:00"
		TINFO:2,11,0,"1073741824"
		TINFO:2,27,0,"Pokemon_t02.mkv"
		TINFO:3,8,0,"4"
		TINFO:3,9,0,"0:22:00"
		TINFO:3,11,0,"1073741824"
		TINFO:3,27,0,"Pokemon_t03.mkv"
		"""
}

struct `Season folder and names` {
	let library: TemporaryLibrary

	var showFolder: URL {
		library.library.tvShowsFolder.appending(path: "Pokemon", directoryHint: .isDirectory)
	}

	init() throws {
		self.library = try TemporaryLibrary()
	}

	@Test
	func `names episodes for the show and season`() throws {
		let season = try Season(show: "Pokemon", number: 4)
		#expect(season.episodeNameFormat.name(forEpisode: 7) == "Pokemon - S04E07.mkv")
	}

	@Test
	func `names a new folder for its number and its name`() throws {
		let unnamed = try Season(show: "Pokemon", number: 4)
		let named = try Season(show: "Pokemon", number: 4, name: "Johto League Champions")
		let expected = showFolder.appending(path: "Season 04", directoryHint: .isDirectory)
		#expect(try unnamed.folder(in: library.library) == expected)
		#expect(named.folderName == "Season 04 - Johto League Champions")
	}

	@Test
	func `uses the show's folder for the season whatever its name`() throws {
		let existing = showFolder.appending(path: "Season 4 - Orange Islands", directoryHint: .isDirectory)
		let other = showFolder.appending(path: "Season 14 - Black & White", directoryHint: .isDirectory)
		for folder in [existing, other] {
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		}

		let season = try Season(show: "Pokemon", number: 4, name: "Johto League Champions")
		#expect(try season.folder(in: library.library) == existing)
	}

	@Test
	func `refuses a show with two folders for the season`() throws {
		for name in ["Season 04", "Season 04 - Johto League Champions"] {
			let folder = showFolder.appending(path: name, directoryHint: .isDirectory)
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		}

		let season = try Season(show: "Pokemon", number: 4)
		#expect(throws: (any Error).self) {
			try season.folder(in: library.library)
		}
	}

	@Test
	func `refuses names that can't name a folder`() {
		#expect(throws: (any Error).self) {
			try Season(show: "", number: 1)
		}
		#expect(throws: (any Error).self) {
			try Season(show: "Pokemon: Indigo/Orange", number: 1)
		}
		#expect(throws: (any Error).self) {
			try Season(show: "Pokemon", number: 1, name: "Indigo/Orange")
		}
	}
}

struct `Episode plan` {
	let disc: Disc
	let season: Season
	let library: Library

	init() throws {
		self.disc = try Disc(robotOutput: PokemonDisc.info)
		self.season = try Season(show: "Pokemon", number: 4)
		self.library = try TemporaryLibrary().library
	}

	@Test
	func `rips every title in order when no titles are given`() throws {
		let plan = try EpisodePlan(season: season, firstEpisode: 9, titleNumbers: [], disc: disc, library: library)
		let expected = [
			"Pokemon - S04E09.mkv",
			"Pokemon - S04E10.mkv",
			"Pokemon - S04E11.mkv",
			"Pokemon - S04E12.mkv",
		]
		expectNoDifference(plan.files.map(\.fileName), expected)
		expectNoDifference(plan.files.map(\.title.number), [0, 1, 2, 3])
		#expect(plan.folder == library.tvShowsFolder.appending(path: "Pokemon/Season 04/", directoryHint: .isDirectory))
	}

	@Test
	func `numbers the titles given in the order they're given`() throws {
		let plan = try EpisodePlan(season: season, firstEpisode: 1, titleNumbers: [3, 1], disc: disc, library: library)
		let expected = try [
			PlannedFile(title: disc.title(3), fileName: "Pokemon - S04E01.mkv"),
			PlannedFile(title: disc.title(1), fileName: "Pokemon - S04E02.mkv"),
		]
		expectNoDifference(plan.files, expected)
	}

	@Test
	func `refuses a title the disc doesn't have, or one given twice`() {
		for titleNumbers in [[1, 4], [1, 1]] {
			#expect(throws: (any Error).self, "\(titleNumbers)") {
				try EpisodePlan(
					season: season,
					firstEpisode: 1,
					titleNumbers: titleNumbers,
					disc: disc,
					library: library,
				)
			}
		}
	}
}

struct `Title numbers argument` {
	@Test
	func `reads numbers separated by commas`() throws {
		try expectNoDifference(TVShow.titleNumbers("2,3, 4,5"), [2, 3, 4, 5])
	}

	@Test
	func `rejects anything but numbers`() {
		for text in ["", "2,", "2,,3", "two", "-1"] {
			#expect(throws: (any Error).self, "\(text)") {
				try TVShow.titleNumbers(text)
			}
		}
	}
}

struct `TV ripper` {
	let makemkvcon: StandInMakeMKV
	let library: TemporaryLibrary

	var ripper: Ripper {
		Ripper(makeMKV: makemkvcon.makeMKV, library: library.library)
	}

	init() throws {
		self.makemkvcon = try StandInMakeMKV(output: PokemonDisc.info)
		self.library = try TemporaryLibrary()
	}

	@Test
	func `rips each title as an episode and files it in the season's folder`() async throws {
		let season = try Season(show: "Pokemon", number: 4, name: "Johto League Champions")
		try await ripper.rip(episodesOf: season, firstEpisode: 1, titleNumbers: [1, 2, 3])

		let expected = [
			"Inbox",
			"Movies",
			"TV Shows",
			"TV Shows/Pokemon",
			"TV Shows/Pokemon/Season 04 - Johto League Champions",
			"TV Shows/Pokemon/Season 04 - Johto League Champions/Pokemon - S04E01.mkv",
			"TV Shows/Pokemon/Season 04 - Johto League Champions/Pokemon - S04E02.mkv",
			"TV Shows/Pokemon/Season 04 - Johto League Champions/Pokemon - S04E03.mkv",
		]
		try expectNoDifference(library.contents(), expected)
	}

	@Test
	func `rips nothing when the library already has an episode`() async throws {
		let folder = library.library.tvShowsFolder.appending(path: "Pokemon/Season 04", directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		try "".write(to: folder.appending(path: "Pokemon - S04E02.mkv"), atomically: true, encoding: .utf8)

		let season = try Season(show: "Pokemon", number: 4)
		await #expect(throws: (any Error).self) {
			try await ripper.rip(episodesOf: season, firstEpisode: 1, titleNumbers: [1, 2, 3])
		}
		#expect(try makemkvcon.calls().allSatisfy { !$0.contains(" mkv ") })
	}

	@Test
	func `rips nothing when the library's drive isn't mounted`() async throws {
		try FileManager.default.removeItem(at: library.library.tvShowsFolder)
		let season = try Season(show: "Pokemon", number: 4)
		await #expect(throws: (any Error).self) {
			try await ripper.rip(episodesOf: season, firstEpisode: 1, titleNumbers: [])
		}
		#expect(try makemkvcon.calls().isEmpty)
	}
}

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
	func `refuses a title the disc doesn't have`() {
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 1)
		#expect(throws: (any Error).self) {
			try SplitPlan(season: season, firstEpisode: 1, titleNumber: 4, split: split, disc: disc, library: library)
		}
	}
}

struct `TV options` {
	@Test
	func `takes every split option together`() throws {
		let arguments = ["Pokemon", "--season", "4", "--episode", "1", "--split-first", "2", "--split-step", "4"]
		_ = try TVShow.parse(arguments + ["--split-count", "4"])
		_ = try TVShow.parse(arguments + ["--split-count", "4", "--split-title", "0"])
	}

	@Test
	func `refuses titles with split options, some split options alone, and zeros`() {
		let arguments = ["Pokemon", "--season", "4", "--episode", "1"]
		let rejected = [
			["--titles", "1,2", "--split-first", "2", "--split-step", "4", "--split-count", "4"],
			["--split-first", "2", "--split-step", "4"],
			["--split-title", "0"],
			["--split-first", "2", "--split-step", "0", "--split-count", "4"],
		]
		for options in rejected {
			#expect(throws: (any Error).self, "\(options)") {
				try TVShow.parse(arguments + options)
			}
		}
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
		try await ripper.rip(episodesOf: season, firstEpisode: 1, splitting: nil, at: split)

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
			try await ripper.rip(episodesOf: season, firstEpisode: 1, splitting: 0, at: split)
		}

		let contents = try library.contents()
		#expect(contents.contains("Inbox/Pokemon Johto League Champions/Pokemon_t00.mkv"))
		#expect(!contents.contains { $0.hasPrefix("TV Shows/") })
	}
}
