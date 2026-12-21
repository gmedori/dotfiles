/// One of a video file's audio tracks.
struct AudioTrack: Hashable, Sendable {
	/// The track's index in the file, which is the number `ffprobe` shows and the one `--audio` takes.
	var index: Int

	/// The codec, like `ac3` or `truehd`.
	var codec: String

	/// The codec's profile, like `DTS-HD MA`, or `nil` when it has none.
	var profile: String? = nil

	/// The number of channels, like 6 for 5.1.
	var channelCount: Int

	/// The language's code, like `eng`, or `und` when the file doesn't say.
	var language: String

	/// The track's name, or `nil` when it has none.
	var title: String? = nil

	/// Whether the track plays unless another is picked.
	var isDefault = false

	/// What the file says the track is, by its flags or its name, or `nil` when the file doesn't say.
	var labeledKind: TrackKind? = nil

	/// Whether the track is in a format that keeps every bit of the original sound, which takes up the most space.
	var isLossless: Bool {
		Self.losslessCodecs.contains(codec)
			|| codec.hasPrefix("pcm_")
			|| profile?.hasPrefix("DTS-HD MA") == true
	}

	/// The track in a few words, like "eng, ac3, Surround 5.1".
	var summary: String {
		[language, profile ?? codec, title ?? "\(channelCount) channels"].joined(separator: ", ")
	}
}

// MARK: - Static Members

extension AudioTrack {
	/// The codecs that are always lossless. DTS is lossless only in one of its profiles, and PCM has many codecs.
	private static let losslessCodecs: Set = ["truehd", "mlp", "flac", "alac"]
}
