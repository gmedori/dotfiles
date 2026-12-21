/// What's on an audio track.
enum TrackKind: String, Hashable, Sendable {
	/// The video's sound, as everyone hears it.
	case soundtrack

	/// The soundtrack with a narrator who describes what's on screen, for people who can't see it.
	case audioDescription

	/// People who made the video talking over it.
	case commentary
}

// MARK: - UI Helpers

extension TrackKind {
	/// The kind in lowercase words, as it reads in a sentence.
	var name: String {
		switch self {
			case .soundtrack: "soundtrack"
			case .audioDescription: "audio description"
			case .commentary: "commentary"
		}
	}
}
