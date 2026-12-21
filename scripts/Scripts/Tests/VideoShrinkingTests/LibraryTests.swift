import CustomDump
import Foundation
import Testing
@testable import VideoShrinking

struct `Library files` {
	let library: Library

	init() throws {
		let root = FileManager.default
			.temporaryDirectory
			.appending(path: "shrink-library-\(UUID().uuidString)", directoryHint: .isDirectory)
		self.library = Library(root: root)
		let paths = [
			"Movies/Hoth (1980)/Hoth (1980).mkv",
			"Movies/Endor (1983)/Endor (1983).mp4",
			"TV Shows/Pokemon/Season 04 - Johto/Pokemon - S04E10.mkv",
			"TV Shows/Pokemon/Season 04 - Johto/Pokemon - S04E09.mkv",
			"TV Shows/Pokemon/Season 04 - Johto/Pokemon - S04E09 - Compressed.mkv",
			"TV Shows/Pokemon/Season 04 - Johto/Pokemon - S04E09.srt",
			"TV Shows/Pokemon/Season 05/Pokemon - S05E01.mkv",
			"TV Shows/Pokemon/Season 05/Featurettes/Meet Ash.mkv",
			"TV Shows/Guilty Pikachu/Guilty Pikachu - s01e07.mkv",
		]
		for path in paths {
			let file = root.appending(path: path)
			try FileManager.default.createDirectory(
				at: file.deletingLastPathComponent(),
				withIntermediateDirectories: true,
			)
			try "".write(to: file, atomically: true, encoding: .utf8)
		}
	}

	@Test
	func `finds a movie whatever kind of file it is`() throws {
		#expect(try library.movieFile(named: "Hoth (1980)").lastPathComponent == "Hoth (1980).mkv")
		#expect(try library.movieFile(named: "Endor (1983)").lastPathComponent == "Endor (1983).mp4")
		#expect(throws: (any Error).self) { try library.movieFile(named: "Hoth") }
	}

	@Test
	func `finds a season's episodes in order, without copies or extras`() throws {
		let names = { (files: [URL]) in files.map(\.lastPathComponent) }
		try expectNoDifference(
			names(library.episodeFiles(of: "Pokemon", season: 4, episodes: [])),
			["Pokemon - S04E09.mkv", "Pokemon - S04E10.mkv"],
		)
		try expectNoDifference(
			names(library.episodeFiles(of: "Pokemon", season: 4, episodes: [10])),
			["Pokemon - S04E10.mkv"],
		)
		try expectNoDifference(
			names(library.episodeFiles(of: "Guilty Pikachu", season: 1, episodes: [])),
			["Guilty Pikachu - s01e07.mkv"],
		)
	}

	@Test
	func `refuses a show, season, or episode it doesn't have`() {
		#expect(throws: (any Error).self) { try library.episodeFiles(of: "Digimon", season: 1, episodes: []) }
		#expect(throws: (any Error).self) { try library.episodeFiles(of: "Pokemon", season: 6, episodes: []) }
		#expect(throws: (any Error).self) { try library.episodeFiles(of: "Pokemon", season: 4, episodes: [9, 11]) }
	}
}
