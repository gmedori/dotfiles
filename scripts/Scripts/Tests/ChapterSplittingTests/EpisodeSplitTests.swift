import CustomDump
import Testing
@testable import ChapterSplitting

struct `Episode split` {
	@Test
	func `starts an episode every few chapters from the first chapter`() {
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 8)
		let expected: [UInt] = [1, 5, 9, 13, 17, 21, 25, 29]
		let got = split.startingChapters
		expectNoDifference(got, expected)
	}

	@Test
	func `skips the chapters before the first chapter`() {
		let split = EpisodeSplit(firstChapter: 3, chaptersPerEpisode: 2, episodeCount: 3)
		let expected: [UInt] = [3, 5, 7]
		let got = split.startingChapters
		expectNoDifference(got, expected)
	}

	@Test
	func `lists the starting chapters the way mkvmerge takes them`() {
		let split = EpisodeSplit(firstChapter: 2, chaptersPerEpisode: 4, episodeCount: 3)
		#expect(split.chapterList == "2,6,10")
	}

	@Test
	func `lists no chapters for no episodes`() {
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 0)
		#expect(split.chapterList.isEmpty)
		#expect(split.episodeFiles(startingAt: 1, namedBy: EpisodeNameFormat("Eevee %n.mkv")).isEmpty)
	}

	@Test
	func `names each of mkvmerge's files for its episode, from the starting episode`() {
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 3)
		let expected = [
			EpisodeSplit.EpisodeFile(intermediateName: "output-001.mkv", episodeName: "Pokemon S04E09.mkv"),
			EpisodeSplit.EpisodeFile(intermediateName: "output-002.mkv", episodeName: "Pokemon S04E10.mkv"),
			EpisodeSplit.EpisodeFile(intermediateName: "output-003.mkv", episodeName: "Pokemon S04E11.mkv"),
		]
		let got = split.episodeFiles(startingAt: 9, namedBy: EpisodeNameFormat("Pokemon S04E%n.mkv"))
		expectNoDifference(got, expected)
	}

	@Test
	func `names the files after the one mkvmerge makes from the chapters before the first chapter`() {
		let split = EpisodeSplit(firstChapter: 2, chaptersPerEpisode: 4, episodeCount: 2)
		let expected = [
			EpisodeSplit.EpisodeFile(intermediateName: "output-002.mkv", episodeName: "Pokemon S04E01.mkv"),
			EpisodeSplit.EpisodeFile(intermediateName: "output-003.mkv", episodeName: "Pokemon S04E02.mkv"),
		]
		let got = split.episodeFiles(startingAt: 1, namedBy: EpisodeNameFormat("Pokemon S04E%n.mkv"))
		expectNoDifference(got, expected)
		#expect(split.nonEpisodeFileNames == ["output-001.mkv"])
	}

	@Test
	func `makes no file before the first episode when it starts at chapter 1`() {
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 2)
		#expect(split.nonEpisodeFileNames.isEmpty)
	}

	@Test
	func `splits off the chapters after the last episode when the title's chapter count is known`() {
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 7, chapterCount: 30)
		expectNoDifference(split.splitChapters, [1, 5, 9, 13, 17, 21, 25, 29])
		expectNoDifference(split.nonEpisodeFileNames, ["output-008.mkv"])
	}

	@Test
	func `leaves the chapters after the last episode in its file when the title's chapter count isn't known`() {
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 7)
		expectNoDifference(split.splitChapters, [1, 5, 9, 13, 17, 21, 25])
		#expect(split.nonEpisodeFileNames.isEmpty)
	}

	@Test
	func `splits off nothing after a last episode that ends with the title`() {
		let split = EpisodeSplit(episodes: [1 ... 4, 5 ... 8], chapterCount: 8)
		expectNoDifference(split.splitChapters, [1, 5])
	}

	@Test
	func `splits off the chapters between episodes`() {
		let split = EpisodeSplit(episodes: [1 ... 4, 6 ... 9], chapterCount: 9)
		expectNoDifference(split.splitChapters, [1, 5, 6])
		let expected = [
			EpisodeSplit.EpisodeFile(intermediateName: "output-001.mkv", episodeName: "Pokemon S04E01.mkv"),
			EpisodeSplit.EpisodeFile(intermediateName: "output-003.mkv", episodeName: "Pokemon S04E02.mkv"),
		]
		let got = split.episodeFiles(startingAt: 1, namedBy: EpisodeNameFormat("Pokemon S04E%n.mkv"))
		expectNoDifference(got, expected)
		expectNoDifference(split.nonEpisodeFileNames, ["output-002.mkv"])
	}

	@Test
	func `asks mkvmerge to split the file at the chapter each episode starts at`() {
		let split = EpisodeSplit(firstChapter: 2, chaptersPerEpisode: 4, episodeCount: 3)
		let expected = ["-o", "output-%03d.mkv", "--split", "chapters:2,6,10", "Pokemon_t00.mkv"]
		let got = split.mkvmergeArguments(forFileAtPath: "Pokemon_t00.mkv")
		expectNoDifference(got, expected)
	}

	@Test
	func `pads the numbers of mkvmerge's files to three digits`() {
		#expect(EpisodeSplit.intermediateFileName(7) == "output-007.mkv")
		#expect(EpisodeSplit.intermediateFileName(42) == "output-042.mkv")
		#expect(EpisodeSplit.intermediateFileName(151) == "output-151.mkv")
	}
}

struct `Episode name format` {
	@Test
	func `pads an episode number to two digits`() {
		let format = EpisodeNameFormat("Clone Wars S01E%n.mkv")
		#expect(format.name(forEpisode: 3) == "Clone Wars S01E03.mkv")
		#expect(format.name(forEpisode: 22) == "Clone Wars S01E22.mkv")
	}

	@Test
	func `pads an episode number from 100 on to four digits`() {
		let format = EpisodeNameFormat("Pokemon - %n.mkv")
		#expect(format.name(forEpisode: 99) == "Pokemon - 99.mkv")
		#expect(format.name(forEpisode: 100) == "Pokemon - 0100.mkv")
		#expect(format.name(forEpisode: 101) == "Pokemon - 0101.mkv")
		#expect(format.name(forEpisode: 276) == "Pokemon - 0276.mkv")
	}

	@Test
	func `puts the number wherever the pattern has it`() {
		let format = EpisodeNameFormat("Episode %n - Pikachu's Goodbye.mkv")
		#expect(format.name(forEpisode: 39) == "Episode 39 - Pikachu's Goodbye.mkv")
	}

	@Test
	func `keeps a pattern without a number as it is`() {
		let format = EpisodeNameFormat("Mewtwo Strikes Back.mkv")
		#expect(format.name(forEpisode: 1) == "Mewtwo Strikes Back.mkv")
	}
}
