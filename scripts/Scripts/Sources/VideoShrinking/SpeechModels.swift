import AVFAudio
import FoundationModels
import Speech

/// The models on the Mac that `shrink` listens to audio tracks with.
struct SpeechModels: Sendable {
	/// Writes out what's said in each of the audio files at the given URLs, in the language with the given code.
	/// Returns nothing when this Mac can't transcribe that language.
	var transcribe: @Sendable (_ files: [URL], _ language: String) async throws -> [String]

	/// Says what kind of track the given lines of speech were added on, or returns `nil` when the model can't tell or
	/// won't answer.
	var judge: @Sendable (_ addedSpeech: [String]) async -> TrackKind?
}

// MARK: - Static Members

extension SpeechModels {
	/// Apple's on-device models. Without macOS 26, which introduced them, these can't transcribe any language.
	static let onDevice = SpeechModels(
		transcribe: { files, language in
			guard #available(macOS 26, *) else { return [] }

			return try await transcribeOnDevice(files, language: language)
		},
		judge: { addedSpeech in
			guard #available(macOS 26, *) else { return nil }

			return await judgeOnDevice(addedSpeech)
		},
	)

	/// The most characters of speech the language model is given, which keeps the prompt well inside its context
	/// window.
	private static let judgedCharacterCount = 1500

	/// What the language model is told about the lines it's given.
	private static let judgingInstructions = """
		These lines were spoken on an extra audio track of a movie. Identify the track. \
		Commentary is directors, producers, or actors chatting about how the movie was made. \
		Audio description is a narrator describing on-screen action in the present tense, like "He runs to the door." \
		Soundtrack is characters talking to each other.
		"""
}

// MARK: - Private Helpers

extension SpeechModels {
	/// Transcribes `files` with the system's speech model for `language`. Returns nothing when that model isn't
	/// installed, instead of downloading it.
	@available(macOS 26, *)
	private static func transcribeOnDevice(_ files: [URL], language: String) async throws -> [String] {
		let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language))
		guard
			let locale,
			await SpeechTranscriber.installedLocales.contains(where: { $0.identifier == locale.identifier })
		else {
			return []
		}

		// A process can use a language's model only once it has reserved the language.
		try await AssetInventory.reserve(locale: locale)
		var transcripts: [String] = []
		for file in files {
			try await transcripts.append(transcript(of: file, locale: locale))
		}
		return transcripts
	}

	/// Transcribes the audio in `file`, which is speech in the language of `locale`.
	@available(macOS 26, *)
	private static func transcript(of file: URL, locale: Locale) async throws -> String {
		let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
		let analyzer = SpeechAnalyzer(modules: [transcriber])
		async let transcript = transcriber.results.reduce(into: "") { text, result in
			text += String(result.text.characters)
		}

		// The transcriber's results end only once the analyzer finishes, even when there's no audio to analyze.
		if let end = try await analyzer.analyzeSequence(from: AVAudioFile(forReading: file)) {
			try await analyzer.finalizeAndFinish(through: end)
		} else {
			await analyzer.cancelAndFinishNow()
		}
		return try await transcript
	}

	/// Asks the system's language model what kind of track `addedSpeech` is from.
	@available(macOS 26, *)
	private static func judgeOnDevice(_ addedSpeech: [String]) async -> TrackKind? {
		let session = LanguageModelSession(
			model: SystemLanguageModel(guardrails: .permissiveContentTransformations),
			instructions: judgingInstructions,
		)
		let lines = addedSpeech.joined(separator: "\n").prefix(judgedCharacterCount)
		// Ignoring the error here means a model that's unavailable, or that refuses the lines as unsafe, leaves the
		// question to the user.
		let response = try? await session.respond(
			to: "Lines: \(lines)",
			generating: JudgedTrack.self,
			options: GenerationOptions(samplingMode: .greedy),
		)
		return response?.content.kind.trackKind
	}
}

/// The language model's answer about a track.
@available(macOS 26, *)
@Generable
private struct JudgedTrack {
	/// The kinds the model can choose from. The model reads the cases' names, so they say more than `TrackKind`'s do.
	@Generable
	enum Kind {
		case movieSoundtrack
		case filmmakerCommentary
		case audioDescription

		/// The same kind as a `TrackKind`.
		var trackKind: TrackKind {
			switch self {
				case .movieSoundtrack: .soundtrack
				case .filmmakerCommentary: .commentary
				case .audioDescription: .audioDescription
			}
		}
	}

	/// The kind the model chose.
	var kind: Kind
}
