import CustomDump
import Testing
@testable import VideoShrinking

struct `Transcript comparison` {
	@Test
	func `tells the kinds of tracks apart by the words they share with the main track`() {
		let expected: [String: TranscriptComparison.Verdict] = [
			Dialogue.soundtrack: .certain(.soundtrack),
			Dialogue.audioDescription: .certain(.audioDescription),
			Dialogue.commentary: .certain(.commentary),
			Dialogue.briefAudioDescription: .unclear(possibleKinds: [.soundtrack, .audioDescription]),
		]
		for (transcript, verdict) in expected {
			let comparison = TranscriptComparison(mainSamples: [Dialogue.soundtrack], trackSamples: [transcript])
			expectNoDifference(comparison.verdict, verdict)
		}
	}

	@Test
	func `allows for a narrator who talks over some of the characters' lines`() {
		let sentences = Dialogue.soundtrack.split(separator: ". ")
		let narration = String(
			repeating: "The trooper raises his blaster and backs slowly through the open door. ",
			count: 6,
		)
		let track = narration + sentences.dropFirst(3).joined(separator: ". ")
		let comparison = TranscriptComparison(mainSamples: [Dialogue.soundtrack], trackSamples: [track])
		expectNoDifference(comparison.verdict, .unclear(possibleKinds: [.commentary, .audioDescription]))
	}

	@Test
	func `ignores differences in case and punctuation`() {
		let shouted = Dialogue.soundtrack.uppercased().replacing(".", with: "!")
		let comparison = TranscriptComparison(mainSamples: [Dialogue.soundtrack], trackSamples: [shouted])
		#expect(comparison.sharedWordCount == comparison.mainWordCount)
	}

	@Test
	func `finds the speech that only the track has, without short stretches`() {
		let comparison = TranscriptComparison(
			mainSamples: ["Pikachu, use Thunderbolt!", "I choose you!"],
			trackSamples: ["Ash points at Onix. Pikachu, use Thunderbolt!", "Oh, I choose you! Pikachu leaps forward."],
		)
		expectNoDifference(comparison.addedSpeech, ["Ash points at Onix.", "Pikachu leaps forward."])
	}

	@Test
	func `can't tell what a track is when the main track has little speech`() {
		let comparison = TranscriptComparison(mainSamples: ["Pika pika!"], trackSamples: ["Pika pika!"])
		expectNoDifference(comparison.verdict, .unclear(possibleKinds: []))
	}
}
