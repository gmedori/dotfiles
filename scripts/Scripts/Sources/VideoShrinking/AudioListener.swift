import CommandKit
import Foundation

/// Works out what's on each of a video's audio tracks by listening to them.
struct AudioListener: Sendable {
	/// The tools that take samples of the tracks.
	var tools: MediaTools

	/// The models that listen to the samples.
	var models: SpeechModels

	/// Works out what's on each audio track of `file`. Only tracks in the main track's language are listened to, since
	/// the others have nothing to be compared with. A track that the file labels keeps its label.
	func heardTracks(in file: VideoFile) async throws -> [HeardTrack] {
		guard let mainTrack = file.mainAudioTrack else { return [] }

		let unlabeledTracks = file.audioTracks.filter { track in
			track != mainTrack && track.language == mainTrack.language && track.labeledKind == nil
		}
		let samples = unlabeledTracks.isEmpty ? [:] : try await transcripts(of: [mainTrack] + unlabeledTracks, in: file)

		var heardTracks: [HeardTrack] = []
		for track in file.audioTracks {
			if track == mainTrack {
				heardTracks.append(HeardTrack(track: track, finding: .kind(.soundtrack), quote: samples[track]?.first))
			} else if let kind = track.labeledKind {
				heardTracks.append(HeardTrack(track: track, finding: .kind(kind)))
			} else if track.language != mainTrack.language {
				heardTracks.append(HeardTrack(track: track, finding: .otherLanguage))
			} else {
				await heardTracks.append(
					heardTrack(track, samples: samples[track] ?? [], mainSamples: samples[mainTrack] ?? [])
				)
			}
		}
		return heardTracks
	}
}

// MARK: - Supporting Types

/// An audio track, with what listening to it found.
struct HeardTrack: Hashable, Sendable {
	/// What listening to a track found.
	enum Finding: Hashable, Sendable {
		/// The track is this kind.
		case kind(TrackKind)

		/// The track is in a different language than the main track, so it wasn't listened to.
		case otherLanguage

		/// The track is in the main track's language, but it isn't clear what kind it is.
		case unknown
	}

	/// The track.
	var track: AudioTrack

	/// What was found.
	var finding: Finding

	/// Some of what's said on the track, to help the user recognize it.
	var quote: String? = nil
}

// MARK: - Static Members

extension AudioListener {
	/// Where in the video the samples start, as fractions of its length. The second group is taken only when the first
	/// has too little speech, or leaves it unclear what a track is.
	private static var sampleGroups: [[Double]] {
		[firstSampleStart, secondGroupStart].map { start in
			(0 ..< samplesPerGroup).map { start + Double($0) * sampleSpacing }
		}
	}

	/// Where the first group's first sample starts.
	private static let firstSampleStart = 0.15

	/// Where the second group's first sample starts, halfway between two of the first group's.
	private static let secondGroupStart = 0.3

	/// How far apart a group's samples are.
	private static let sampleSpacing = 0.3

	/// The number of samples in a group.
	private static let samplesPerGroup = 3

	/// The length of each sample in seconds.
	private static let sampleLength = 45

	/// The number of words on the main track that make the samples long enough.
	private static let targetWordCount = 100

	/// The sample rate that the speech model listens at, in hertz.
	private static let sampleRate = 16000
}

// MARK: - Private Helpers

extension AudioListener {
	/// Works out what's on `track` from its samples and the main track's.
	private func heardTrack(_ track: AudioTrack, samples: [String], mainSamples: [String]) async -> HeardTrack {
		let comparison = TranscriptComparison(mainSamples: mainSamples, trackSamples: samples)
		let quote = comparison.addedSpeech.max { $0.count < $1.count } ?? samples.first
		switch comparison.verdict {
			case let .certain(kind):
				return HeardTrack(track: track, finding: .kind(kind), quote: quote)
			case let .unclear(possibleKinds):
				guard
					!possibleKinds.isEmpty,
					!comparison.addedSpeech.isEmpty,
					let kind = await models.judge(comparison.addedSpeech),
					possibleKinds.contains(kind)
				else {
					return HeardTrack(track: track, finding: .unknown, quote: quote)
				}

				return HeardTrack(track: track, finding: .kind(kind), quote: quote)
		}
	}

	/// Transcribes samples of `tracks`, the main one first, that are taken at the same times on every track. The
	/// transcripts are empty when this Mac can't transcribe the tracks' language.
	private func transcripts(of tracks: [AudioTrack], in file: VideoFile) async throws -> [AudioTrack: [String]] {
		let folder = try TemporaryFolder()
		defer { folder.delete() }

		var transcripts: [AudioTrack: [String]] = [:]
		for starts in Self.sampleGroups {
			for start in starts {
				let sampleFiles = tracks.map { track in
					folder.url.appending(path: "\(start)-\(track.index).wav", directoryHint: .notDirectory)
				}
				try await tools.runFFmpeg(
					["-ss", String(start * file.duration), "-i", file.url.path(percentEncoded: false)]
						+ zip(tracks, sampleFiles).flatMap { track, sampleFile in
							[
								"-map", "0:\(track.index)", "-t", String(Self.sampleLength),
								"-ac", "1", "-ar", String(Self.sampleRate), sampleFile.path(percentEncoded: false),
							]
						}
				)
				let texts = try await models.transcribe(sampleFiles, tracks[0].language)
				guard !texts.isEmpty else { return [:] }

				for (track, text) in zip(tracks, texts) {
					transcripts[track, default: []].append(text)
				}
			}
			let mainSamples = transcripts[tracks[0], default: []]
			let isClear = tracks.dropFirst().allSatisfy { track in
				let comparison = TranscriptComparison(
					mainSamples: mainSamples,
					trackSamples: transcripts[track, default: []],
				)
				guard case .certain = comparison.verdict else { return false }

				return comparison.mainWordCount >= Self.targetWordCount
			}
			if isClear {
				break
			}
		}
		return transcripts
	}
}
