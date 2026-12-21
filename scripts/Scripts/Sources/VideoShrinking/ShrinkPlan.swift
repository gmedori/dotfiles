import Foundation

/// How a video's compressed copy is made.
struct ShrinkPlan: Hashable, Sendable {
	/// The original.
	var source: VideoFile

	/// The audio tracks that go in the copy.
	var audio: AudioPlan

	/// Where the copy goes, beside the original.
	var destination: URL {
		Self.destination(for: source.url)
	}

	/// The copy's width and height in pixels, which are the original's, scaled down to fit in 1080p.
	var size: (width: Int, height: Int) {
		let width = Double(source.picture.width)
		let height = Double(source.picture.height)
		let scale = min(1, Self.maximumWidth / width, Self.maximumHeight / height)
		guard scale < 1 else { return (source.picture.width, source.picture.height) }

		return (Self.evenSize(width * scale), Self.evenSize(height * scale))
	}

	/// Whether the original's video is already as small as the copy's would be.
	var isAlreadySmall: Bool {
		guard let bitRate = source.picture.bitRate else { return false }

		let share = Double(size.width * size.height) / (Self.maximumWidth * Self.maximumHeight)
		return bitRate <= Self.smallBitRate * share
	}

	/// The arguments for `ffmpeg` that write the copy to `file`, without the cover images. `ffmpeg` can only copy those
	/// into an MKV file as more video tracks.
	func ffmpegArguments(writingTo file: URL) -> [String] {
		let indexes = [source.picture.index]
			+ audio.keptTracks.map(\.track.index)
			+ source.subtitles.map(\.index)
			+ source.attachmentIndexes
		return ["-i", source.url.path(percentEncoded: false)]
			+ indexes.flatMap { ["-map", "0:\($0)"] }
			+ ["-c", "copy"]
			+ pictureArguments
			+ audioArguments
			+ source.subtitles.enumerated().flatMap { position, subtitle in
				subtitle.isMP4Text ? ["-c:s:\(position)", "srt"] : []
			}
			+ [file.path(percentEncoded: false)]
	}

	/// The ways that `copy`, which was made with this plan, differs from what the plan calls for, each a full
	/// sentence.
	func problems(with copy: VideoFile) -> [String] {
		var problems: [String] = []
		if abs(copy.duration - source.duration) > Self.durationTolerance {
			problems.append("The copy is \(Int(copy.duration)) seconds long, not \(Int(source.duration)).")
		}
		let expectedLanguages = audio.keptTracks.map(\.track.language)
		let languages = copy.audioTracks.map(\.language)
		if languages != expectedLanguages {
			problems.append("The copy's audio is in \(languages), not \(expectedLanguages).")
		}
		if copy.mainAudioTrack.flatMap(copy.audioTracks.firstIndex) != audio.keptTracks.firstIndex(where: \.isDefault) {
			problems.append("The copy plays the wrong audio track by default.")
		}
		if copy.subtitles.count != source.subtitles.count {
			problems.append("The copy has \(copy.subtitles.count) subtitle tracks, not \(source.subtitles.count).")
		}
		if copy.covers.count != source.covers.count {
			problems.append("The copy has \(copy.covers.count) cover images, not \(source.covers.count).")
		}
		if copy.chapterCount != source.chapterCount {
			problems.append("The copy has \(copy.chapterCount) chapters, not \(source.chapterCount).")
		}
		if (copy.picture.width, copy.picture.height) != size {
			problems.append(
				"The copy is \(copy.picture.width)x\(copy.picture.height), not \(size.width)x\(size.height)."
			)
		}
		return problems
	}
}

// MARK: - Static Members

extension ShrinkPlan {
	/// The width of 1080p video, in pixels.
	private static let maximumWidth = 1920.0

	/// The height of 1080p video, in pixels.
	private static let maximumHeight = 1080.0

	/// The bit rate at which 1080p video is already small, 6 Mbps. Smaller video is small at a lower one.
	private static let smallBitRate = 6_000_000.0

	/// The most seconds that a copy's length can differ from the original's. The two can differ a little, because each
	/// file's length runs to the end of its longest track.
	private static let durationTolerance = 2.0

	/// The channels in 5.1 audio, which is the most that AC3 holds.
	private static let surroundChannelCount = 6

	/// The number that a scaled width or height has to be a multiple of for x265.
	private static let sizeMultiple = 2

	/// `size` in whole pixels, rounded down to an even number.
	private static func evenSize(_ size: Double) -> Int {
		Int(size) / sizeMultiple * sizeMultiple
	}

	/// Where the compressed copy of the video at `url` goes.
	static func destination(for url: URL) -> URL {
		let name = url.deletingPathExtension().lastPathComponent
		return url.deletingLastPathComponent()
			.appending(path: "\(name)\(Library.compressedSuffix).mkv", directoryHint: .notDirectory)
	}
}

// MARK: - Private Helpers

extension ShrinkPlan {
	/// The arguments that compress the video.
	private var pictureArguments: [String] {
		var filters: [String] = []
		if source.picture.isInterlaced {
			filters.append("bwdif=mode=send_frame:deint=interlaced")
		}
		if size != (source.picture.width, source.picture.height) {
			filters.append("scale=\(size.width):\(size.height):flags=lanczos")
		}
		return ["-c:v:0", "libx265", "-preset", "medium", "-crf", "24", "-x265-params", "log-level=error"]
			+ (filters.isEmpty ? [] : ["-filter:v:0", filters.joined(separator: ",")])
	}

	/// The arguments that convert audio tracks and mark the default one.
	private var audioArguments: [String] {
		audio.keptTracks.enumerated().flatMap { position, keptTrack in
			var arguments: [String] = []
			if keptTrack.isConverted {
				let isSurround = keptTrack.track.channelCount >= Self.surroundChannelCount
				arguments += [
					"-c:a:\(position)", "ac3",
					"-b:a:\(position)", isSurround ? "640k" : "192k",
					"-ac:a:\(position)", isSurround ? "6" : "2",
					"-metadata:s:a:\(position)", "title=\(isSurround ? "Surround 5.1" : "Stereo")",
				]
			}
			if keptTrack.isDefault {
				// ffmpeg marks a subtitle track as a default by itself unless a track's flags are set here.
				arguments += ["-disposition:a:\(position)", "+default"]
			}
			return arguments
		}
	}
}
