import CommandKit
import Foundation
import System
@testable import VideoShrinking

/// Stand-ins for `ffmpeg`, `ffprobe`, and `mkvpropedit`, which record their arguments. A video in these tests is a
/// file that holds what `ffprobe` would print about it, so the stand-in `ffprobe` prints the file. The stand-in
/// `ffmpeg` makes empty samples, and makes copies out of the file set with `setCopy(_:)`.
struct StandInMediaTools {
	/// The folder that holds the scripts and the arguments they were given.
	let directory: URL

	/// Tools that run the stand-ins.
	var tools: MediaTools {
		MediaTools(ffmpeg: executable("ffmpeg"), ffprobe: executable("ffprobe"), mkvpropedit: executable("mkvpropedit"))
	}

	init() throws {
		self.directory = FileManager.default
			.temporaryDirectory
			.appending(path: "shrink-stand-ins-\(UUID().uuidString)", directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let scripts = [
			"ffprobe": """
				#!/bin/sh
				for file; do :; done
				cat "$file"
				""",
			"ffmpeg": """
				#!/bin/sh
				dir="$(dirname "$0")"
				echo "$@" >> "$dir/ffmpeg-calls"
				for file; do :; done
				case "$file" in
					*.wav | *.jpg | *.png) exit 0 ;;
				esac
				if [ -e "$dir/fail-ffmpeg" ]; then
					touch "$file"
					echo "Error opening the Death Star's plans"
					exit 1
				fi
				echo "out_time_us=30000000"
				echo "progress=end"
				cp "$dir/copy" "$file"
				""",
			"mkvpropedit": """
				#!/bin/sh
				dir="$(dirname "$0")"
				echo "$@" >> "$dir/mkvpropedit-calls"
				if [ -e "$dir/break-mkvpropedit" ]; then
					echo "Library not loaded: the hyperdrive motivator" >&2
					exit 134
				fi
				""",
		]
		for (name, script) in scripts {
			let file = directory.appending(path: name)
			try script.write(to: file, atomically: true, encoding: .utf8)
			try FileManager.default.setAttributes(
				[.posixPermissions: 0o755],
				ofItemAtPath: file.path(percentEncoded: false),
			)
		}
	}

	/// Makes the stand-in `ffmpeg` write `video` as every copy.
	func setCopy(_ video: ProbedVideo) throws {
		try video.json.write(to: directory.appending(path: "copy"), atomically: true, encoding: .utf8)
	}

	/// Makes the stand-in `ffmpeg` fail partway through every copy.
	func failToCopy() throws {
		try "".write(to: directory.appending(path: "fail-ffmpeg"), atomically: true, encoding: .utf8)
	}

	/// Makes the stand-in `mkvpropedit` fail to start.
	func breakMKVPropEdit() throws {
		try "".write(to: directory.appending(path: "break-mkvpropedit"), atomically: true, encoding: .utf8)
	}

	/// The arguments of every run of the stand-in `ffmpeg` that made a copy, not samples or covers, in order.
	func copyCalls() throws -> [String] {
		try calls("ffmpeg").filter { $0.hasSuffix(".mkv") }
	}

	/// The arguments of every run of the stand-in named `name`, in order, each separated by spaces.
	func calls(_ name: String) throws -> [String] {
		let calls = directory.appending(path: "\(name)-calls")
		guard FileManager.default.fileExists(atPath: calls.path(percentEncoded: false)) else { return [] }

		return try String(contentsOf: calls, encoding: .utf8).split(separator: "\n").map(String.init)
	}

	/// The stand-in named `name`, to run in place of the tool.
	private func executable(_ name: String) -> Executable {
		.path(FilePath(directory.appending(path: name).path(percentEncoded: false)))
	}
}

/// A video to write as the JSON that `ffprobe` prints about it.
struct ProbedVideo {
	/// The streams' JSON objects, after the video's.
	var streams: [String]

	/// The video's width and height in pixels.
	var size = (width: 1920, height: 1080)

	/// The order of the video's fields.
	var fieldOrder = "progressive"

	/// The video's bit rate, in bits per second.
	var bitRate = 20_000_000

	/// The video's length in seconds.
	var duration = 60.0

	/// The number of chapters.
	var chapterCount = 2

	/// What `ffprobe` prints about the video.
	var json: String {
		let picture = """
			{"index": 0, "codec_type": "video", "codec_name": "h264", "width": \(size.width), "height": \(size.height), \
			"field_order": "\(fieldOrder)", "tags": {"BPS-eng": "\(bitRate)"}}
			"""
		let chapters = Array(repeating: "{}", count: chapterCount).joined(separator: ", ")
		return """
			{"streams": [\(([picture] + streams).joined(separator: ", "))], "chapters": [\(chapters)], \
			"format": {"duration": "\(duration)", "bit_rate": "30000000"}}
			"""
	}

	/// The JSON object of an audio stream.
	static func audio(
		_ index: Int,
		_ codec: String,
		language: String = "eng",
		title: String = "Surround 5.1",
		profile: String = "unknown",
		channels: Int = 6,
		isDefault: Bool = false,
	) -> String {
		"""
		{"index": \(index), "codec_type": "audio", "codec_name": "\(codec)", "profile": "\(profile)", \
		"channels": \(channels), "tags": {"language": "\(language)", "title": "\(title)"}, \
		"disposition": {"default": \(isDefault ? 1 : 0)}}
		"""
	}

	/// The JSON object of a subtitle stream.
	static func subtitle(_ index: Int, _ codec: String = "hdmv_pgs_subtitle") -> String {
		#"{"index": \#(index), "codec_type": "subtitle", "codec_name": "\#(codec)"}"#
	}

	/// The JSON object of a cover image, which is a video stream.
	static func cover(_ index: Int) -> String {
		"""
		{"index": \(index), "codec_type": "video", "codec_name": "mjpeg", "width": 640, "height": 360, \
		"disposition": {"attached_pic": 1}}
		"""
	}
}

/// What's said on each kind of track, at one time in a video.
enum Dialogue {
	/// The characters' lines.
	static let soundtrack = """
		These are not the droids you are looking for. He can go about his business. Move along. I do not understand how \
		we got past those troops. I thought we were dead. The Force can have a strong influence on the weak minded. You \
		will find it a powerful ally. Do you really think we will find a pilot here who can take us to Alderaan?
		"""

	/// The characters' lines, with a narrator between them.
	static let audioDescription = """
		The old man waves his hand slowly at the trooper. These are not the droids you are looking for. He can go about \
		his business. Move along. The speeder glides through the crowded street and stops outside a cantina. I do not \
		understand how we got past those troops. I thought we were dead. Luke climbs out and a small creature strokes \
		the hood. The Force can have a strong influence on the weak minded. You will find it a powerful ally. Do you \
		really think we will find a pilot here who can take us to Alderaan?
		"""

	/// The characters' lines, with a narrator who says only a little.
	static let briefAudioDescription = """
		These are not the droids you are looking for. He can go about his business. Move along. The speeder drives away \
		down the dusty street. I do not understand how we got past those troops. I thought we were dead. The Force can \
		have a strong influence on the weak minded. He gets out. You will find it a powerful ally. Do you really think we \
		will find a pilot here who can take us to Alderaan?
		"""

	/// The filmmakers talking over the video.
	static let commentary = """
		We shot this whole scene in Tunisia during the second week, and it was so hot that the makeup kept melting. Our \
		effects crew built that speeder on top of a little three wheeled car. George wanted mirrors along the bottom so it \
		would look like it was floating. Everybody loved working on this sequence, even though the sand got into every camera.
		"""
}

extension SpeechModels {
	/// Models that hear `transcripts` on the tracks with those numbers, the same in every sample, and answer `judgment`
	/// about any speech.
	static func standIn(hearing transcripts: [Int: String], judgment: TrackKind? = nil) -> SpeechModels {
		SpeechModels(
			transcribe: { files, _ in
				files.map { file in
					// A sample is named for its start and its track's number, like `0.15-2.wav`.
					let name = file.deletingPathExtension().lastPathComponent
					return name.split(separator: "-").last.flatMap { Int($0) }.flatMap { transcripts[$0] } ?? ""
				}
			},
			judge: { _ in judgment },
		)
	}

	/// Models that can't transcribe any language.
	static let unavailable = SpeechModels(transcribe: { _, _ in [] }, judge: { _ in nil })
}
