import CustomDump
import Testing
@testable import VideoShrinking

struct `Audio plan` {
	@Test
	func `drops lossless audio, commentary, and audio description`() throws {
		let main = track(1, "truehd")
		let plan = try plan(
			for: [
				HeardTrack(track: main, finding: .kind(.soundtrack)),
				HeardTrack(track: track(2, "ac3"), finding: .kind(.soundtrack)),
				HeardTrack(track: track(3, "ac3"), finding: .kind(.audioDescription)),
				HeardTrack(track: track(4, "ac3", language: "spa"), finding: .otherLanguage),
				HeardTrack(track: track(5, "ac3"), finding: .kind(.commentary)),
			],
			mainTrack: main,
		)
		let expectedTracks = [
			AudioPlan.KeptTrack(track: track(2, "ac3"), isConverted: false, isDefault: true),
			AudioPlan.KeptTrack(track: track(4, "ac3", language: "spa"), isConverted: false, isDefault: false),
		]
		expectNoDifference(plan.keptTracks, expectedTracks)
		expectNoDifference(plan.droppedTracks.map(\.track.index), [1, 3, 5])
		expectNoDifference(plan.droppedTracks.map(\.reason), ["lossless", "audio description", "commentary"])
	}

	@Test
	func `converts a language's only soundtrack when it's lossless`() throws {
		let main = track(1, "flac", language: "jpn")
		let plan = try plan(
			for: [
				HeardTrack(track: main, finding: .kind(.soundtrack)),
				HeardTrack(track: track(2, "flac"), finding: .otherLanguage),
			],
			mainTrack: main,
		)
		let expected = [
			AudioPlan.KeptTrack(track: main, isConverted: true, isDefault: true),
			AudioPlan.KeptTrack(track: track(2, "flac"), isConverted: true, isDefault: false),
		]
		expectNoDifference(plan.keptTracks, expected)
	}

	@Test
	func `never keeps commentary in place of a lossless soundtrack`() throws {
		let main = track(1, "truehd")
		let plan = try plan(
			for: [
				HeardTrack(track: main, finding: .kind(.soundtrack)),
				HeardTrack(track: track(2, "ac3"), finding: .kind(.commentary)),
			],
			mainTrack: main,
		)
		expectNoDifference(plan.keptTracks, [AudioPlan.KeptTrack(track: main, isConverted: true, isDefault: true)])
	}

	@Test
	func `makes the regular track with the most channels the default`() throws {
		let main = track(1, "truehd")
		let plan = try plan(
			for: [
				HeardTrack(track: main, finding: .kind(.soundtrack)),
				HeardTrack(track: track(2, "ac3", channelCount: 2), finding: .kind(.soundtrack)),
				HeardTrack(track: track(3, "ac3", channelCount: 6), finding: .kind(.soundtrack)),
			],
			mainTrack: main,
		)
		expectNoDifference(plan.keptTracks.filter(\.isDefault).map(\.track.index), [3])
	}

	@Test
	func `asks about a track it couldn't identify`() {
		let main = track(1, "ac3")
		let decision = AudioPlan.decision(
			for: [
				HeardTrack(track: main, finding: .kind(.soundtrack)),
				HeardTrack(track: track(2, "ac3"), finding: .unknown),
			],
			mainTrack: main,
		)
		expectNoDifference(decision, .undecided(reason: "It isn't clear what's on track 2."))
	}

	@Test
	func `asks which of another language's regular tracks replaces its lossless one`() {
		let main = track(1, "ac3")
		let decision = AudioPlan.decision(
			for: [
				HeardTrack(track: main, finding: .kind(.soundtrack)),
				HeardTrack(track: track(2, "truehd", language: "jpn"), finding: .otherLanguage),
				HeardTrack(track: track(3, "ac3", language: "jpn"), finding: .otherLanguage),
				HeardTrack(track: track(4, "ac3", language: "jpn"), finding: .otherLanguage),
			],
			mainTrack: main,
		)
		expectNoDifference(decision, .undecided(reason: "It isn't clear which track in jpn is the regular soundtrack."))
	}

	@Test
	func `keeps the tracks the user chose, and refuses a number that isn't a track's`() throws {
		let tracks = [track(1, "truehd"), track(2, "ac3"), track(3, "ac3")]
		let plan = try AudioPlan(keeping: [3, 1], of: tracks, mainTrack: tracks[0])
		let expected = [
			AudioPlan.KeptTrack(track: tracks[0], isConverted: true, isDefault: true),
			AudioPlan.KeptTrack(track: tracks[2], isConverted: false, isDefault: false),
		]
		expectNoDifference(plan.keptTracks, expected)
		#expect(throws: (any Error).self) {
			try AudioPlan(keeping: [66], of: tracks, mainTrack: tracks[0])
		}
	}
}

// MARK: - Private Helpers

extension `Audio plan` {
	private func track(_ index: Int, _ codec: String, language: String = "eng", channelCount: Int = 6) -> AudioTrack {
		AudioTrack(index: index, codec: codec, channelCount: channelCount, language: language)
	}

	/// The plan for `heardTracks`, or a failure when the user would be asked.
	private func plan(for heardTracks: [HeardTrack], mainTrack: AudioTrack) throws -> AudioPlan {
		guard case let .decided(plan) = AudioPlan.decision(for: heardTracks, mainTrack: mainTrack) else {
			throw UnexpectedQuestion()
		}

		return plan
	}

	/// The failure for a question that a test didn't expect.
	private struct UnexpectedQuestion: Error {}
}
