import CommandKit
import CustomDump
import Foundation
import Testing
@testable import VideoShrinking

struct `Video shrinker` {
	let standIns: StandInMediaTools
	let library: Library

	/// A movie with lossless audio, a regular copy of it, and an unlabeled extra track.
	let movie = ProbedVideo(streams: [
		ProbedVideo.audio(1, "truehd", isDefault: true),
		ProbedVideo.audio(2, "ac3"),
		ProbedVideo.audio(3, "ac3", title: "Stereo", channels: 2),
	])

	/// The copy of `movie` that has only its regular soundtrack.
	let movieCopy = ProbedVideo(streams: [ProbedVideo.audio(1, "ac3", isDefault: true)], bitRate: 1_000_000)

	init() throws {
		self.standIns = try StandInMediaTools()
		let root = FileManager.default
			.temporaryDirectory
			.appending(path: "shrink-library-\(UUID().uuidString)", directoryHint: .isDirectory)
		self.library = Library(root: root)
		for folder in [library.moviesFolder, library.tvShowsFolder, library.inbox] {
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		}
		try standIns.setCopy(movieCopy)
	}

	@Test
	func `files a copy without the commentary it heard beside the original`() async throws {
		let file = try add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv")
		try await shrinker(hearing: [1: Dialogue.soundtrack, 2: Dialogue.soundtrack, 3: Dialogue.commentary])
			.shrink([file])

		let expected = [
			"Movies/Hoth (1980)/Hoth (1980) - Compressed.mkv",
			"Movies/Hoth (1980)/Hoth (1980).mkv",
		]
		try expectNoDifference(files(), expected)
		let call = try #require(standIns.copyCalls().first)
		#expect(call.contains("-map 0:0 -map 0:2 -c copy"))
		#expect(try standIns.calls("mkvpropedit").last?.contains("--add-track-statistics-tags") == true)
		#expect(try String(contentsOf: file, encoding: .utf8) == movie.json)
	}

	@Test
	func `attaches the cover once the copy is made`() async throws {
		var movie = movie
		movie.streams.append(ProbedVideo.cover(4))
		var copy = movieCopy
		copy.streams.append(ProbedVideo.cover(2))
		try standIns.setCopy(copy)
		let file = try add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv")
		try await shrinker(models: .unavailable).shrink([file], options: VideoShrinker.Options(audioTracks: [2]))

		let cover = try #require(standIns.calls("ffmpeg").first)
		#expect(cover.contains("-map 0:4 -c copy") && cover.hasSuffix("/cover.jpg"))
		let edit = try #require(standIns.calls("mkvpropedit").last)
		#expect(edit.contains("--add-attachment") && edit.hasSuffix("/cover.jpg"))
	}

	@Test
	func `takes the model's answer about an unclear track only when it's possible`() async throws {
		let file = try add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv")
		let transcripts = [1: Dialogue.soundtrack, 2: Dialogue.soundtrack, 3: Dialogue.briefAudioDescription]
		try await shrinker(hearing: transcripts, judgment: .audioDescription).shrink([file], options: .dryRun)

		// Commentary doesn't have all of the characters' lines, so the model has to be wrong.
		for judgment in [TrackKind.commentary, nil] {
			await #expect(throws: UnexpectedQuestion.self) {
				try await shrinker(hearing: transcripts, judgment: judgment).shrink([file], options: .dryRun)
			}
		}
	}

	@Test
	func `takes more samples when the first ones don't settle what a track is`() async throws {
		let file = try add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv")
		let clear = [1: Dialogue.soundtrack, 2: Dialogue.soundtrack, 3: Dialogue.commentary]
		try await shrinker(hearing: clear).shrink([file], options: .dryRun)
		#expect(try standIns.calls("ffmpeg").count == 3)

		let unclear = [1: Dialogue.soundtrack, 2: Dialogue.soundtrack, 3: Dialogue.briefAudioDescription]
		try await shrinker(hearing: unclear, judgment: .audioDescription).shrink([file], options: .dryRun)
		#expect(try standIns.calls("ffmpeg").count == 3 + 6)
	}

	@Test
	func `asks about every video before making the first copy`() async throws {
		let files = try [
			add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv"),
			add(movie, "Movies/Endor (1983)/Endor (1983).mkv"),
		]
		try await confirmation(expectedCount: files.count) { confirm in
			var shrinker = shrinker(models: .unavailable)
			shrinker.chooseTracks = { [standIns] _ in
				let copyCalls = try standIns.copyCalls()
				#expect(copyCalls.isEmpty)
				confirm()
				return [2]
			}
			try await shrinker.shrink(files)
		}

		#expect(try standIns.copyCalls().count == 2)
	}

	@Test
	func `keeps the tracks it's told to without listening`() async throws {
		let file = try add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv")
		try await shrinker(models: .unavailable).shrink([file], options: VideoShrinker.Options(audioTracks: [2]))
		#expect(try standIns.calls("ffmpeg").count == 1)
	}

	@Test
	func `makes nothing in a dry run`() async throws {
		let file = try add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv")
		try await shrinker(models: .unavailable)
			.shrink([file], options: VideoShrinker.Options(audioTracks: [2], isDryRun: true))
		try expectNoDifference(files(), ["Movies/Hoth (1980)/Hoth (1980).mkv"])
	}

	@Test
	func `skips videos that are already small or already have a copy`() async throws {
		var smallMovie = movieCopy
		smallMovie.bitRate = 2_000_000
		let small = try add(smallMovie, "Movies/Endor (1983)/Endor (1983).mkv")
		let copied = try add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv")
		_ = try add(movieCopy, "Movies/Hoth (1980)/Hoth (1980) - Compressed.mkv")

		try await shrinker(models: .unavailable).shrink([small, copied])
		#expect(try standIns.calls("ffmpeg").isEmpty)

		try await shrinker(models: .unavailable).shrink([small], options: VideoShrinker.Options(isForced: true))
		#expect(try standIns.copyCalls().count == 1)
	}

	@Test
	func `deletes what a failed copy left, and names the video`() async throws {
		let file = try add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv")
		try standIns.failToCopy()
		let error = try await #require(throws: RuntimeError.self) {
			try await shrinker(models: .unavailable).shrink([file], options: VideoShrinker.Options(audioTracks: [2]))
		}
		expectNoDifference(error.description, "These videos weren't compressed:\n  Hoth (1980).mkv")
		try expectNoDifference(files(), ["Movies/Hoth (1980)/Hoth (1980).mkv"])
	}

	@Test
	func `compresses nothing when mkvpropedit can't run`() async throws {
		let file = try add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv")
		try standIns.breakMKVPropEdit()
		let error = try await #require(throws: RuntimeError.self) {
			try await shrinker(models: .unavailable).shrink([file], options: VideoShrinker.Options(audioTracks: [2]))
		}
		#expect(error.description.contains("Library not loaded: the hyperdrive motivator"))
		#expect(try standIns.copyCalls().isEmpty)
	}

	@Test
	func `leaves a copy that isn't right in the inbox`() async throws {
		var shortCopy = movieCopy
		shortCopy.duration = 10
		try standIns.setCopy(shortCopy)
		let file = try add(movie, "Movies/Hoth (1980)/Hoth (1980).mkv")
		await #expect(throws: RuntimeError.self) {
			try await shrinker(models: .unavailable).shrink([file], options: VideoShrinker.Options(audioTracks: [2]))
		}
		try expectNoDifference(files(), ["Inbox/Hoth (1980) - Compressed.mkv", "Movies/Hoth (1980)/Hoth (1980).mkv"])
	}
}

// MARK: - Private Helpers

/// The failure for a question that a test didn't expect.
private struct UnexpectedQuestion: Error {}

extension VideoShrinker.Options {
	/// Options that only show what the copies would have.
	fileprivate static let dryRun = VideoShrinker.Options(isDryRun: true)
}

extension `Video shrinker` {
	/// A shrinker that runs the stand-in tools and fails when it has to ask a question.
	private func shrinker(models: SpeechModels) -> VideoShrinker {
		var shrinker = VideoShrinker(library: library)
		shrinker.tools = standIns.tools
		shrinker.models = models
		shrinker.chooseTracks = { _ in throw UnexpectedQuestion() }
		return shrinker
	}

	private func shrinker(hearing transcripts: [Int: String], judgment: TrackKind? = nil) -> VideoShrinker {
		shrinker(models: .standIn(hearing: transcripts, judgment: judgment))
	}

	/// Adds `video` to the library at `path`.
	private func add(_ video: ProbedVideo, _ path: String) throws -> URL {
		let file = library.root.appending(path: path, directoryHint: .notDirectory)
		try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
		try video.json.write(to: file, atomically: true, encoding: .utf8)
		return file
	}

	/// The paths of the library's files, sorted.
	private func files() throws -> [String] {
		let root = library.root.resolvingSymlinksInPath().path(percentEncoded: false)
		return try #require(FileManager.default.enumerator(atPath: root))
			.compactMap { $0 as? String }
			.filter { $0.hasSuffix(".mkv") }
			.sorted()
	}
}
