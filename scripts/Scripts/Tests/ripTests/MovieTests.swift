import CommandKit
import CustomDump
import Foundation
import Testing
import VideoShrinking
@testable import rip

struct `Recorded disc info` {
	@Test
	func `reads every title MakeMKV kept from the Trolls Blu-ray`() throws {
		let disc = try Disc(robotOutput: RecordedOutput.trollsBluRayInfo())
		#expect(disc.name == "Trolls")
		expectNoDifference(disc.titles.map(\.number), Array(0 ..< 42))
	}

	@Test
	func `picks the first of the feature's equally long playlists`() throws {
		let disc = try Disc(robotOutput: RecordedOutput.trollsBluRayInfo())
		let expected = Disc.Title(
			number: 1,
			duration: .seconds(1 * 3600 + 32 * 60 + 26),
			size: 27_336_265_728,
			chapterCount: 24,
			outputFileName: "Trolls_t01.mkv",
			sourceFileName: "00850.mpls",
		)
		expectNoDifference(disc.longestTitle, expected)
	}
}

struct `Extra argument` {
	@Test
	func `reads a title number and a kind`() {
		expectNoDifference(Extra(argument: "5:featurette"), Extra(titleNumber: 5, kind: .featurette))
	}

	@Test
	func `reads a name after the kind, colons and all`() {
		let expected = Extra(titleNumber: 12, kind: .short, name: "Star Wars: Visions")
		expectNoDifference(Extra(argument: "12:short:Star Wars: Visions"), expected)
	}

	@Test
	func `rejects an extra it can't read`() {
		for argument in ["5", "5:", "Endor:featurette", "5:bloopers", "5:featurette:", "5:featurette:Hoth/Echo Base"] {
			#expect(Extra(argument: argument) == nil, "\(argument)")
		}
	}

	@Test
	func `names the file with the kind's suffix`() {
		#expect(Extra(titleNumber: 5, kind: .featurette, name: "How to Draw a Dragon").fileName
			== "How to Draw a Dragon-featurette.mkv")
		#expect(Extra(titleNumber: 7, kind: .trailer).fileName == "Title 7-trailer.mkv")
	}
}

struct `Movie plan` {
	let disc: Disc
	let library = Library(root: URL(filePath: "/Volumes/Gyarados/Plex", directoryHint: .isDirectory))

	init() throws {
		self.disc = try Disc(robotOutput: RecordedOutput.trollsBluRayInfo())
	}

	@Test
	func `rips the longest title into a folder named for the movie`() throws {
		let plan = try MoviePlan(movie: "Trolls (2016)", disc: disc, featureNumber: nil, extras: [], library: library)
		#expect(plan.folder.path(percentEncoded: false) == "/Volumes/Gyarados/Plex/Movies/Trolls (2016)/")
		expectNoDifference(plan.files.map(\.title.number), [1])
		expectNoDifference(plan.files.map(\.fileName), ["Trolls (2016).mkv"])
	}

	@Test
	func `rips the title asked for as the feature, and the extras after it in order`() throws {
		let extras = [
			Extra(titleNumber: 21, kind: .short, name: "Trolls Holiday"),
			Extra(titleNumber: 5, kind: .featurette),
		]
		let plan = try MoviePlan(movie: "Trolls (2016)", disc: disc, featureNumber: 2, extras: extras, library: library)
		expectNoDifference(plan.files.map(\.title.number), [2, 21, 5])
		expectNoDifference(plan.files.map(\.fileName), [
			"Trolls (2016).mkv",
			"Trolls Holiday-short.mkv",
			"Title 5-featurette.mkv",
		])
	}

	@Test
	func `refuses a name without a year`() {
		#expect(throws: (any Error).self) {
			try MoviePlan(movie: "Trolls", disc: disc, featureNumber: nil, extras: [], library: library)
		}
	}

	@Test
	func `refuses a title the disc doesn't have`() {
		#expect(throws: (any Error).self) {
			try MoviePlan(movie: "Trolls (2016)", disc: disc, featureNumber: 42, extras: [], library: library)
		}
		#expect(throws: (any Error).self) {
			let extras = [Extra(titleNumber: 151, kind: .featurette)]
			_ = try MoviePlan(movie: "Trolls (2016)", disc: disc, featureNumber: nil, extras: extras, library: library)
		}
	}

	@Test
	func `refuses to rip a title twice`() {
		#expect(throws: (any Error).self) {
			let extras = [Extra(titleNumber: 1, kind: .featurette)]
			_ = try MoviePlan(movie: "Trolls (2016)", disc: disc, featureNumber: nil, extras: extras, library: library)
		}
	}

	@Test
	func `refuses two extras with the same file name`() {
		#expect(throws: (any Error).self) {
			let extras = [
				Extra(titleNumber: 5, kind: .featurette, name: "Poppy"),
				Extra(titleNumber: 6, kind: .featurette, name: "Poppy"),
			]
			_ = try MoviePlan(movie: "Trolls (2016)", disc: disc, featureNumber: nil, extras: extras, library: library)
		}
	}
}

struct `Movie ripper` {
	let makemkvcon: StandInMakeMKV
	let library: TemporaryLibrary

	var ripper: Ripper {
		Ripper(makeMKV: makemkvcon.makeMKV, library: library.library)
	}

	init() throws {
		self.makemkvcon = try StandInMakeMKV(output: RecordedOutput.trollsBluRayInfo())
		self.library = try TemporaryLibrary()
	}

	@Test
	func `rips the feature and extras, files them, and removes the staging folder`() async throws {
		let extras = [Extra(titleNumber: 5, kind: .featurette, name: "Poppy's Party")]
		try await ripper.rip(movie: "Trolls (2016)", featureNumber: nil, extras: extras)

		let expected = [
			"Inbox",
			"Movies",
			"Movies/Trolls (2016)",
			"Movies/Trolls (2016)/Poppy's Party-featurette.mkv",
			"Movies/Trolls (2016)/Trolls (2016).mkv",
			"TV Shows",
		]
		try expectNoDifference(library.contents(), expected)

		let rips = try makemkvcon.calls().filter { $0.contains(" mkv ") }
		let inbox = library.library
			.inbox
			.appending(path: "Trolls", directoryHint: .isDirectory)
			.path(percentEncoded: false)
		let expectedRips = [
			"-r --minlength=120 --progress=-same mkv disc:0 1 \(inbox)",
			"-r --minlength=120 --progress=-same mkv disc:0 5 \(inbox)",
		]
		expectNoDifference(rips, expectedRips)
		#expect(try makemkvcon.drutilCalls() == ["status", "eject"])
	}

	@Test
	func `keeps the rip and says how to try again when its compressed copy fails`() async throws {
		var ripper = ripper
		// The stand-in's rip is an empty file, so there's no video in it to compress.
		ripper.shrinker = VideoShrinker(library: library.library)
		let error = try await #require(throws: RuntimeError.self) {
			try await ripper.rip(movie: "Trolls (2016)", featureNumber: nil, extras: [])
		}
		#expect(error.description.hasSuffix(#"  shrink "Trolls (2016)""#))
		#expect(try library.contents().contains("Movies/Trolls (2016)/Trolls (2016).mkv"))
		#expect(try makemkvcon.drutilCalls() == ["status", "eject"])
	}

	@Test
	func `starts a title over when makemkvcon fails on it, up to twice`() async throws {
		try makemkvcon.failToRip(times: 2)
		try await ripper.rip(movie: "Trolls (2016)", featureNumber: nil, extras: [])

		#expect(try makemkvcon.calls().count { $0.contains(" mkv ") } == 3)
		#expect(try library.contents().contains("Movies/Trolls (2016)/Trolls (2016).mkv"))
	}

	@Test
	func `files the movie beside what its folder already holds`() async throws {
		let folder = library.library.moviesFolder.appending(path: "Trolls (2016)")
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		try "".write(to: folder.appending(path: "Trolls Holiday-short.mkv"), atomically: true, encoding: .utf8)

		try await ripper.rip(movie: "Trolls (2016)", featureNumber: nil, extras: [])

		let expected = [
			"Inbox",
			"Movies",
			"Movies/Trolls (2016)",
			"Movies/Trolls (2016)/Trolls (2016).mkv",
			"Movies/Trolls (2016)/Trolls Holiday-short.mkv",
			"TV Shows",
		]
		try expectNoDifference(library.contents(), expected)
	}

	@Test
	func `rips nothing when the library already has the movie`() async throws {
		let folder = library.library.moviesFolder.appending(path: "Trolls (2016)")
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		try "".write(to: folder.appending(path: "Trolls (2016).mkv"), atomically: true, encoding: .utf8)

		await #expect(throws: (any Error).self) {
			try await ripper.rip(movie: "Trolls (2016)", featureNumber: nil, extras: [])
		}
		#expect(try makemkvcon.calls().allSatisfy { !$0.contains(" mkv ") })
	}

	@Test
	func `rips nothing when the library's drive isn't mounted`() async throws {
		try FileManager.default.removeItem(at: library.library.moviesFolder)
		await #expect(throws: (any Error).self) {
			try await ripper.rip(movie: "Trolls (2016)", featureNumber: nil, extras: [])
		}
		#expect(try makemkvcon.calls().isEmpty)
	}

	@Test
	func `rips nothing when an earlier rip left files in the inbox`() async throws {
		let staging = library.library.inbox.appending(path: "Trolls")
		try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
		try "".write(to: staging.appending(path: "Trolls_t01.mkv"), atomically: true, encoding: .utf8)

		await #expect(throws: (any Error).self) {
			try await ripper.rip(movie: "Trolls (2016)", featureNumber: nil, extras: [])
		}
		#expect(try makemkvcon.calls().allSatisfy { !$0.contains(" mkv ") })
	}

	@Test
	func `files nothing when a rip fails`() async throws {
		try makemkvcon.failToRip()
		let error = await #expect(throws: (any Error).self) {
			try await ripper.rip(movie: "Trolls (2016)", featureNumber: nil, extras: [])
		}
		let expected = """
			makemkvcon failed to rip title 1.
			  Failed to save title "Endor"
			"""
		let got = try String(describing: #require(error))
		expectNoDifference(got, expected)
		#expect(try makemkvcon.calls().count { $0.contains(" mkv ") } == 3)
		#expect(try !library.contents().contains { $0.hasPrefix("Movies/") })
		#expect(try makemkvcon.drutilCalls().isEmpty)
	}
}
