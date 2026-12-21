/// How what's said on an audio track compares with what's said on the video's main track at the same times.
struct TranscriptComparison: Hashable, Sendable {
	/// The number of words on the main track.
	private(set) var mainWordCount = 0

	/// The number of words on the track.
	private(set) var trackWordCount = 0

	/// The number of words that are on both, in the same order.
	private(set) var sharedWordCount = 0

	/// The stretches of speech that only the track has, leaving out short ones, which are mostly words that the two
	/// transcripts spell differently.
	private(set) var addedSpeech: [String] = []

	/// What the comparison says about the track.
	var verdict: Verdict {
		guard mainWordCount >= Self.minimumWordCount else { return .unclear(possibleKinds: []) }

		let sharedShare = Double(sharedWordCount) / Double(mainWordCount)
		let addedShare = trackWordCount == 0 ? 0 : 1 - Double(sharedWordCount) / Double(trackWordCount)
		if sharedShare >= Self.soundtrackSharedShare {
			if addedShare <= Self.soundtrackAddedShare {
				return .certain(.soundtrack)
			}
			return addedShare >= Self.descriptionAddedShare
				? .certain(.audioDescription)
				: .unclear(possibleKinds: [.soundtrack, .audioDescription])
		}
		if sharedShare <= Self.commentarySharedShare, addedShare >= Self.commentaryAddedShare {
			return .certain(.commentary)
		}
		// A narrator can talk over enough of the characters' lines that audio description shares as little as this.
		return addedShare >= Self.extraSpeechAddedShare
			? .unclear(possibleKinds: [.commentary, .audioDescription])
			: .unclear(possibleKinds: [.soundtrack, .commentary, .audioDescription])
	}

	/// Compares each transcript in `trackSamples` with the one at the same place in `mainSamples`, which is of the
	/// main track at the same time in the video.
	init(mainSamples: [String], trackSamples: [String]) {
		for (mainSample, trackSample) in zip(mainSamples, trackSamples) {
			let trackText = trackSample.split(whereSeparator: \.isWhitespace)
			let mainWords = mainSample.split(whereSeparator: \.isWhitespace).map(Self.normalized)
			let trackWords = trackText.map(Self.normalized)
			mainWordCount += mainWords.count
			trackWordCount += trackWords.count

			var nextTrackWord = 0
			for match in Self.matches(between: mainWords, and: trackWords) {
				sharedWordCount += match.count
				addSpeech(trackText[nextTrackWord ..< match.lowerBound])
				nextTrackWord = match.upperBound
			}
			addSpeech(trackText[nextTrackWord...])
		}
	}
}

// MARK: - Supporting Types

extension TranscriptComparison {
	/// What a comparison says about a track.
	enum Verdict: Hashable, Sendable {
		/// The track is clearly this kind.
		case certain(TrackKind)

		/// The track could be any of these kinds, or the main track has too little speech to tell when there are none.
		case unclear(possibleKinds: Set<TrackKind>)
	}
}

// MARK: - Static Members

extension TranscriptComparison {
	/// The fewest words the main track needs for a comparison to mean anything.
	static let minimumWordCount = 30

	/*
	 The shares below come from comparing 60 tracks of 24 movies and a TV episode. Copies of the soundtrack shared at
	 least 0.74 of the main track's words, and nearly always 0.82, and at most 0.24 of their words were new. Audio
	 description shared at least 0.65, with at least 0.20 new. Commentary shared at most 0.55, with at least 0.57 new.
	 */

	/// The smallest share of the main track's words that a copy of the soundtrack or audio description has.
	private static let soundtrackSharedShare = 0.8

	/// The largest share of a track's words that can be new when it's clearly a copy of the soundtrack.
	private static let soundtrackAddedShare = 0.12

	/// The smallest share of a track's words that are new when it's clearly audio description.
	private static let descriptionAddedShare = 0.25

	/// The largest share of the main track's words that a track has when it's clearly commentary.
	private static let commentarySharedShare = 0.45

	/// The smallest share of a track's words that are new when it's clearly commentary.
	private static let commentaryAddedShare = 0.8

	/// The smallest share of a track's words that are new when the track can't be a copy of the soundtrack, even one
	/// that
	/// was transcribed badly.
	private static let extraSpeechAddedShare = 0.5

	/// The fewest words in a stretch of added speech.
	private static let minimumAddedWordCount = 3
}

// MARK: - Private Helpers

extension TranscriptComparison {
	/// Adds `words` to the added speech, when there are enough of them.
	private mutating func addSpeech(_ words: ArraySlice<Substring>) {
		guard words.count >= Self.minimumAddedWordCount else { return }

		addedSpeech.append(words.joined(separator: " "))
	}

	/// `word` in lowercase, without punctuation, so the two transcripts' words match however they're written.
	private static func normalized(_ word: Substring) -> String {
		word.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" }
	}

	/// The ranges of `trackWords` that are also in `mainWords`, in the same order in both. Each one is the longest run
	/// of words that the two share between the runs around it.
	private static func matches(between mainWords: [String], and trackWords: [String]) -> [Range<Int>] {
		var matches: [Range<Int>] = []
		var remaining = [(main: mainWords.indices, track: trackWords.indices)]
		while let (main, track) = remaining.popLast() {
			guard let run = longestRun(in: mainWords[main], and: trackWords[track]) else { continue }

			matches.append(run.track)
			remaining.append((main.lowerBound ..< run.main.lowerBound, track.lowerBound ..< run.track.lowerBound))
			remaining.append((run.main.upperBound ..< main.upperBound, run.track.upperBound ..< track.upperBound))
		}
		return matches.sorted { $0.lowerBound < $1.lowerBound }
	}

	/// Where the longest run of words that's in both `mainWords` and `trackWords` is in each, or `nil` when they have
	/// no words in common.
	private static func longestRun(
		in mainWords: ArraySlice<String>,
		and trackWords: ArraySlice<String>,
	) -> (main: Range<Int>, track: Range<Int>)? {
		var longest: (main: Range<Int>, track: Range<Int>)? = nil
		// The length of the shared run that ends at each word of the track and at the main track's previous word.
		var previousLengths: [Int: Int] = [:]
		for (mainIndex, mainWord) in zip(mainWords.indices, mainWords) {
			var lengths: [Int: Int] = [:]
			for (trackIndex, trackWord) in zip(trackWords.indices, trackWords) where trackWord == mainWord {
				let length = previousLengths[trackIndex - 1, default: 0] + 1
				lengths[trackIndex] = length
				if length > longest?.main.count ?? 0 {
					longest = (
						main: mainIndex - length + 1 ..< mainIndex + 1,
						track: trackIndex - length + 1 ..< trackIndex + 1,
					)
				}
			}
			previousLengths = lengths
		}
		return longest
	}
}
