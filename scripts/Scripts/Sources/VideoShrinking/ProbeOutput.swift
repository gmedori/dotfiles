/// The JSON that `ffprobe` prints for `-show_streams -show_format -show_chapters`, with its keys in camel case.
struct ProbeOutput: Decodable {
	var streams: [ProbeStream]
	var chapters: [ProbeChapter]
	var format: ProbeFormat
}

/// One of the file's streams in `ffprobe`'s output.
struct ProbeStream: Decodable {
	var index: Int
	var codecType: String?
	var codecName: String?
	var profile: String?
	var width: Int?
	var height: Int?
	var fieldOrder: String?
	var bitRate: String?
	var channels: Int?
	// `ffprobe` leaves this out for a stream without tags.
	// swiftlint:disable:next discouraged_optional_collection
	var tags: [String: String]?
	var disposition: ProbeDisposition?

	/// The bit rate that MKV tools store as a tag, whose name can end in a language, as in `BPS-eng`.
	var taggedBitRate: String? {
		tags?.first { $0.key == "BPS" || $0.key.hasPrefix("BPS-") }?.value
	}

	/// Whether the stream is a cover image, which counts as video.
	var isCover: Bool {
		codecType == "video" && disposition?.attachedPic == 1
	}
}

/// A stream's flags in `ffprobe`'s output, each of which is 1 when it's set.
struct ProbeDisposition: Decodable {
	var `default`: Int?
	var comment: Int?
	var visualImpaired: Int?
	var attachedPic: Int?
}

/// One of the file's chapters in `ffprobe`'s output, which are only counted.
struct ProbeChapter: Decodable {}

/// What `ffprobe`'s output says about the file as a whole.
struct ProbeFormat: Decodable {
	var duration: String?
	var bitRate: String?
}
