import CustomDump
import Foundation
import Testing
@testable import VideoShrinking

struct `Shrink plan` {
	@Test
	func `compresses the video, copies the rest, and leaves out the dropped tracks and the cover`() throws {
		let plan = try plan(
			for: ProbedVideo(streams: [
				ProbedVideo.audio(1, "truehd", isDefault: true),
				ProbedVideo.audio(2, "ac3"),
				ProbedVideo.subtitle(3),
				#"{"index": 4, "codec_type": "attachment"}"#,
				ProbedVideo.cover(5),
			]),
			keeping: [2],
		)
		let got = plan.ffmpegArguments(writingTo: URL(filePath: "/Inbox/Hoth.mkv")).joined(separator: " ")
		let expected = """
			-i /Movies/Hoth.mkv -map 0:0 -map 0:2 -map 0:3 -map 0:4 -c copy \
			-c:v:0 libx265 -preset medium -crf 24 -x265-params log-level=error \
			-disposition:a:0 +default /Inbox/Hoth.mkv
			"""
		#expect(got == expected)
	}

	@Test
	func `converts lossless audio and MP4 subtitles`() throws {
		let plan = try plan(
			for: ProbedVideo(streams: [
				ProbedVideo.audio(1, "flac", channels: 2, isDefault: true),
				ProbedVideo.audio(2, "truehd", language: "jpn", channels: 8),
				ProbedVideo.subtitle(3, "mov_text"),
			]),
			keeping: [1, 2],
		)
		let got = plan.ffmpegArguments(writingTo: URL(filePath: "/Inbox/Hoth.mkv")).joined(separator: " ")
		#expect(got.contains("-c:a:0 ac3 -b:a:0 192k -ac:a:0 2 -metadata:s:a:0 title=Stereo -disposition:a:0 +default"))
		#expect(got.contains("-c:a:1 ac3 -b:a:1 640k -ac:a:1 6 -metadata:s:a:1 title=Surround 5.1"))
		#expect(got.contains("-c:s:0 srt"))
	}

	@Test
	func `scales video down to 1080p with an even width and height`() throws {
		let audio = [ProbedVideo.audio(1, "ac3")]
		let expected = [
			(source: (3840, 2160), copy: (1920, 1080)),
			(source: (3840, 1918), copy: (1920, 958)),
			(source: (2880, 2160), copy: (1440, 1080)),
			(source: (1920, 1080), copy: (1920, 1080)),
			(source: (720, 480), copy: (720, 480)),
		]
		for (source, copy) in expected {
			let plan = try plan(for: ProbedVideo(streams: audio, size: source), keeping: [1])
			#expect(plan.size == copy, "\(source)")
			let isScaled = plan.ffmpegArguments(writingTo: URL(filePath: "/Inbox/Hoth.mkv")).contains { argument in
				argument.contains("scale=\(copy.0):\(copy.1)")
			}
			#expect(isScaled == (source != copy), "\(source)")
		}
	}

	@Test
	func `deinterlaces interlaced video`() throws {
		let video = ProbedVideo(streams: [ProbedVideo.audio(1, "ac3")], size: (720, 480), fieldOrder: "bb")
		let arguments = try plan(for: video, keeping: [1]).ffmpegArguments(writingTo: URL(filePath: "/Inbox/Hoth.mkv"))
		#expect(arguments.contains("bwdif=mode=send_frame:deint=interlaced"))
	}

	@Test
	func `counts video as small at a lower bit rate when the picture is smaller`() throws {
		let expected = [
			(size: (1920, 1080), bitRate: 5_000_000, isSmall: true),
			(size: (1920, 1080), bitRate: 7_000_000, isSmall: false),
			(size: (3840, 2160), bitRate: 7_000_000, isSmall: false),
			(size: (720, 480), bitRate: 5_000_000, isSmall: false),
			(size: (720, 480), bitRate: 900_000, isSmall: true),
		]
		for (size, bitRate, isSmall) in expected {
			let video = ProbedVideo(streams: [ProbedVideo.audio(1, "ac3")], size: size, bitRate: bitRate)
			#expect(try plan(for: video, keeping: [1]).isAlreadySmall == isSmall, "\(size) at \(bitRate)")
		}
	}

	@Test
	func `finds what's wrong with a copy`() throws {
		let original = ProbedVideo(streams: [
			ProbedVideo.audio(1, "ac3", isDefault: true),
			ProbedVideo.audio(2, "ac3", language: "jpn"),
			ProbedVideo.subtitle(3),
		])
		let plan = try plan(for: original, keeping: [1, 2])
		#expect(try plan.problems(with: videoFile(original)).isEmpty)

		var copy = original
		copy.streams = [ProbedVideo.audio(1, "ac3", language: "jpn", isDefault: true)]
		copy.size = (1280, 720)
		copy.duration = 30
		copy.chapterCount = 0
		let expected = [
			"The copy is 30 seconds long, not 60.",
			#"The copy's audio is in ["jpn"], not ["eng", "jpn"]."#,
			"The copy has 0 subtitle tracks, not 1.",
			"The copy has 0 chapters, not 2.",
			"The copy is 1280x720, not 1920x1080.",
		]
		try expectNoDifference(plan.problems(with: videoFile(copy)), expected)
	}
}

// MARK: - Private Helpers

extension `Shrink plan` {
	private func videoFile(_ video: ProbedVideo) throws -> VideoFile {
		try VideoFile(url: URL(filePath: "/Movies/Hoth.mkv"), probeOutput: Data(video.json.utf8))
	}

	/// The plan to copy `video` with the audio tracks numbered `indexes`.
	private func plan(for video: ProbedVideo, keeping indexes: [Int]) throws -> ShrinkPlan {
		let source = try videoFile(video)
		let mainTrack = try #require(source.mainAudioTrack)
		let audio = try AudioPlan(keeping: indexes, of: source.audioTracks, mainTrack: mainTrack)
		return ShrinkPlan(source: source, audio: audio)
	}
}
