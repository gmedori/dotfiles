import CommandKit
import Foundation

extension VideoFile {
	/// Reads the file at `url` from what `ffprobe` printed about it as JSON. Throws when the file has no video.
	init(url: URL, probeOutput: Data) throws {
		let decoder = JSONDecoder()
		decoder.keyDecodingStrategy = .convertFromSnakeCase
		let output = try decoder.decode(ProbeOutput.self, from: probeOutput)
		let path = url.path(percentEncoded: false)
		guard
			let picture = output.streams.first(where: { $0.codecType == "video" && !$0.isCover }),
			let width = picture.width,
			let height = picture.height
		else {
			throw RuntimeError("There's no video in \(path).")
		}
		guard let duration = output.format.duration.flatMap(Double.init) else {
			throw RuntimeError("ffprobe couldn't tell how long \(path) is.")
		}

		self.url = url
		self.duration = duration
		self.chapterCount = output.chapters.count
		self.picture = Picture(
			index: picture.index,
			width: width,
			height: height,
			isInterlaced: Self.interlacedFieldOrders.contains(picture.fieldOrder ?? ""),
			bitRate: (picture.bitRate ?? picture.taggedBitRate ?? output.format.bitRate).flatMap(Double.init),
		)
		self.audioTracks = output.streams.filter { $0.codecType == "audio" }.map(AudioTrack.init(stream:))
		// ffmpeg can't copy a subtitle track in a format that it doesn't know, which has no codec name.
		self.subtitles = output.streams.filter { $0.codecType == "subtitle" && $0.codecName != nil }.map { stream in
			Subtitle(index: stream.index, isMP4Text: stream.codecName == "mov_text")
		}
		self.attachmentIndexes = output.streams.filter { $0.codecType == "attachment" }.map(\.index)
		self.covers = output.streams.filter(\.isCover).map { stream in
			Cover(index: stream.index, isPNG: stream.codecName == "png")
		}
	}
}

// MARK: - Static Members

extension VideoFile {
	/// What `ffprobe` calls the orders that interlaced video can have its fields in.
	private static let interlacedFieldOrders: Set = ["tt", "bb", "tb", "bt"]
}

// MARK: - Private Helpers

extension AudioTrack {
	/// Reads a track from its stream in `ffprobe`'s output.
	fileprivate init(stream: ProbeStream) {
		let title = stream.tags?["title"]
		self.init(
			index: stream.index,
			codec: stream.codecName ?? "unknown",
			profile: stream.profile.flatMap { $0 == "unknown" ? nil : $0 },
			channelCount: stream.channels ?? 0,
			language: stream.tags?["language"] ?? "und",
			title: title,
			isDefault: stream.disposition?.default == 1,
			labeledKind: Self.labeledKind(title: title ?? "", disposition: stream.disposition),
		)
	}

	/// The kind of a track named `title` with the flags in `disposition`, or `nil` when neither one says.
	private static func labeledKind(title: String, disposition: ProbeDisposition?) -> TrackKind? {
		if disposition?.comment == 1 || title.localizedCaseInsensitiveContains("commentary") {
			return .commentary
		}
		if disposition?.visualImpaired == 1 || title.localizedCaseInsensitiveContains("descripti") {
			return .audioDescription
		}
		return nil
	}
}
