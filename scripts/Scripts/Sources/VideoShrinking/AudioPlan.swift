import CommandKit

/// Which of a video's audio tracks go in its compressed copy.
struct AudioPlan: Hashable, Sendable {
	/// The tracks that go in the copy, in the original's order.
	var keptTracks: [KeptTrack]

	/// The tracks that stay only on the original.
	var droppedTracks: [DroppedTrack]

	/// Plans to keep the tracks numbered `indexes`, which the user chose from `tracks`. The main track, `mainTrack`,
	/// stays the default when it's one of them. Throws when a number isn't one of the tracks'.
	init(keeping indexes: [Int], of tracks: [AudioTrack], mainTrack: AudioTrack) throws {
		for index in indexes where !tracks.contains(where: { $0.index == index }) {
			throw RuntimeError(
				(["There's no audio track \(index). The audio tracks are:"] + tracks
					.map { "  \($0.index): \($0.summary)" })
					.joined(separator: "\n")
			)
		}

		self.init(
			keeping: tracks.filter { indexes.contains($0.index) },
			dropping: tracks.filter { !indexes.contains($0.index) }
				.map { DroppedTrack(track: $0, reason: "not chosen") },
			mainTrack: mainTrack,
		)
	}

	/// Plans to keep `tracks`, converting the lossless ones, and drop `droppedTracks`. The default is `mainTrack`, or
	/// the kept track closest to it.
	private init(keeping tracks: [AudioTrack], dropping droppedTracks: [DroppedTrack], mainTrack: AudioTrack) {
		let sameLanguage = tracks.filter { $0.language == mainTrack.language }
		let defaultTrack = tracks.first { $0 == mainTrack }
			?? sameLanguage.first { track in sameLanguage.allSatisfy { $0.channelCount <= track.channelCount } }
			?? tracks.first
		self.keptTracks = tracks.map { track in
			KeptTrack(track: track, isConverted: track.isLossless, isDefault: track == defaultTrack)
		}
		self.droppedTracks = droppedTracks.sorted { $0.track.index < $1.track.index }
	}
}

// MARK: - Supporting Types

extension AudioPlan {
	/// A track that goes in the copy.
	struct KeptTrack: Hashable, Sendable {
		/// The track in the original.
		var track: AudioTrack

		/// Whether the track is converted to AC3, instead of copied as it is.
		var isConverted: Bool

		/// Whether the track plays unless another is picked.
		var isDefault: Bool
	}

	/// A track that stays only on the original.
	struct DroppedTrack: Hashable, Sendable {
		/// The track in the original.
		var track: AudioTrack

		/// Why the copy doesn't have the track, like "commentary".
		var reason: String
	}

	/// A plan, or what the user has to decide before there can be one.
	enum Decision: Hashable, Sendable {
		/// The tracks are clear enough to plan with.
		case decided(AudioPlan)

		/// The user has to choose the tracks, for the given reason, which is a full sentence.
		case undecided(reason: String)
	}
}

// MARK: - Static Members

extension AudioPlan {
	/// Decides which of `heardTracks` to keep. Every language keeps its regular soundtrack, and a lossless track is
	/// kept only when its language has no other, converted to AC3. Commentary and audio description are dropped.
	static func decision(for heardTracks: [HeardTrack], mainTrack: AudioTrack) -> Decision {
		if let unknown = heardTracks.first(where: { $0.finding == .unknown }) {
			return .undecided(reason: "It isn't clear what's on track \(unknown.track.index).")
		}

		var keptTracks: [AudioTrack] = []
		var droppedTracks: [DroppedTrack] = []
		var candidates: [AudioTrack] = []
		for heardTrack in heardTracks {
			switch heardTrack.finding {
				case .kind(.commentary), .kind(.audioDescription):
					let kind = heardTrack.finding == .kind(.commentary) ? TrackKind.commentary : .audioDescription
					droppedTracks.append(DroppedTrack(track: heardTrack.track, reason: kind.name))
				case .kind(.soundtrack), .otherLanguage, .unknown:
					candidates.append(heardTrack.track)
			}
		}

		for (language, tracks) in Dictionary(grouping: candidates, by: \.language) {
			let losslessTracks = tracks.filter(\.isLossless)
			let regularTracks = tracks.filter { !$0.isLossless }
			// The tracks in the main track's language have all been identified as the soundtrack, so any regular one
			// can
			// stand in for a lossless one. In another language, one of several could be something else.
			let isClear = language == mainTrack.language
				|| losslessTracks.isEmpty
				|| regularTracks.count == 1
				|| tracks.count == 1
			guard isClear else {
				return .undecided(reason: "It isn't clear which track in \(language) is the regular soundtrack.")
			}

			let kept = regularTracks.isEmpty ? Array(losslessTracks.prefix(1)) : regularTracks
			keptTracks += kept
			droppedTracks += losslessTracks
				.filter { !kept.contains($0) }
				.map { DroppedTrack(track: $0, reason: "lossless") }
		}

		return .decided(
			AudioPlan(
				keeping: keptTracks.sorted { $0.index < $1.index },
				dropping: droppedTracks,
				mainTrack: mainTrack,
			)
		)
	}
}
