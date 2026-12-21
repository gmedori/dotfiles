import Foundation

/// A video file, with the streams in it that a compressed copy keeps or changes.
struct VideoFile: Hashable, Sendable {
	/// Where the file is.
	var url: URL

	/// The file's length in seconds.
	var duration: Double

	/// The number of chapters.
	var chapterCount: Int

	/// The video itself.
	var picture: Picture

	/// The audio tracks, in order.
	var audioTracks: [AudioTrack]

	/// The subtitle tracks, in order.
	var subtitles: [Subtitle]

	/// The indexes of the attachments, like fonts.
	var attachmentIndexes: [Int]

	/// The cover images, in order.
	var covers: [Cover]

	/// The audio track that plays unless another is picked. It's the first one marked as the default, or the first of
	/// all when none is.
	var mainAudioTrack: AudioTrack? {
		audioTracks.first(where: \.isDefault) ?? audioTracks.first
	}
}

// MARK: - Supporting Types

extension VideoFile {
	/// The file's video stream.
	struct Picture: Hashable, Sendable {
		/// The stream's index in the file.
		var index: Int

		/// The width in pixels.
		var width: Int

		/// The height in pixels.
		var height: Int

		/// Whether the video is interlaced, as it is on most DVDs.
		var isInterlaced: Bool

		/// The bits in each second of video, or in each second of the whole file when the stream doesn't say.
		var bitRate: Double? = nil
	}

	/// One of the file's cover images.
	struct Cover: Hashable, Sendable {
		/// The image's index in the file.
		var index: Int

		/// Whether the image is a PNG, instead of a JPEG.
		var isPNG: Bool

		/// The name that MKV files give a cover image, by which players know what it is.
		var fileName: String {
			isPNG ? "cover.png" : "cover.jpg"
		}
	}

	/// One of the file's subtitle tracks.
	struct Subtitle: Hashable, Sendable {
		/// The track's index in the file.
		var index: Int

		/// Whether the track is in the text format that only MP4 files hold, which has to be converted for an MKV file.
		var isMP4Text: Bool
	}
}
