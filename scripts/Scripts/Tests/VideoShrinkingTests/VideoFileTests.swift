import CustomDump
import Foundation
import Testing
@testable import VideoShrinking

struct `Video file` {
	let url = URL(filePath: "/Movies/Hoth (1980)/Hoth (1980).mkv")

	@Test
	func `reads the streams a copy needs`() throws {
		let video = ProbedVideo(
			streams: [
				ProbedVideo.audio(1, "dts", profile: "DTS-HD MA", channels: 8, isDefault: true),
				ProbedVideo.audio(2, "ac3", title: "Director's Commentary", channels: 2),
				ProbedVideo.subtitle(3),
				ProbedVideo.subtitle(4, "mov_text"),
				#"{"index": 5, "codec_type": "attachment"}"#,
				#"{"index": 6, "codec_type": "data"}"#,
				ProbedVideo.cover(7),
			],
			fieldOrder: "tt",
		)
		let got = try VideoFile(url: url, probeOutput: Data(video.json.utf8))
		let expected = VideoFile(
			url: url,
			duration: 60,
			chapterCount: 2,
			picture: VideoFile.Picture(index: 0, width: 1920, height: 1080, isInterlaced: true, bitRate: 20_000_000),
			audioTracks: [
				AudioTrack(
					index: 1,
					codec: "dts",
					profile: "DTS-HD MA",
					channelCount: 8,
					language: "eng",
					title: "Surround 5.1",
					isDefault: true,
				),
				AudioTrack(
					index: 2,
					codec: "ac3",
					channelCount: 2,
					language: "eng",
					title: "Director's Commentary",
					labeledKind: .commentary,
				),
			],
			subtitles: [
				VideoFile.Subtitle(index: 3, isMP4Text: false),
				VideoFile.Subtitle(index: 4, isMP4Text: true),
			],
			attachmentIndexes: [5],
			covers: [VideoFile.Cover(index: 7, isPNG: false)],
		)
		expectNoDifference(got, expected)
	}

	@Test
	func `tells lossless audio from regular audio`() {
		let lossless = [
			("truehd", nil),
			("flac", nil),
			("pcm_s24le", nil),
			("dts", "DTS-HD MA"),
			("dts", "DTS-HD MA + DTS:X"),
		]
		let regular = [("ac3", nil), ("eac3", nil), ("aac", "LC"), ("dts", "DTS"), ("dts", "DTS-HD HRA")]
		for (codec, profile) in lossless + regular {
			let track = AudioTrack(index: 1, codec: codec, profile: profile, channelCount: 6, language: "eng")
			#expect(track.isLossless == lossless.contains { $0 == (codec, profile) }, "\(codec) \(profile ?? "")")
		}
	}

	@Test
	func `refuses a file with no video but a cover`() {
		let json = #"{"streams": [\#(ProbedVideo.cover(0))], "chapters": [], "format": {"duration": "60"}}"#
		#expect(throws: (any Error).self) {
			try VideoFile(url: url, probeOutput: Data(json.utf8))
		}
	}
}
