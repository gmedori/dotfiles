import CommandKit
import Foundation

/// Makes compressed copies of videos, beside the originals in the library.
public struct VideoShrinker: Sendable {
	/// The library the videos are in, whose inbox holds each copy until it's done.
	var library: Library

	/// The tools that read and write the videos.
	var tools = MediaTools()

	/// The models that listen to the audio tracks.
	var models = SpeechModels.onDevice

	/// Asks the user which audio tracks to keep and returns their numbers, on the terminal unless a test passes
	/// another way to answer.
	var chooseTracks: @Sendable (TrackQuestion) throws -> [Int] = VideoShrinker.askOnTerminal

	/// Creates a shrinker for the videos in `library`.
	public init(library: Library) {
		self.library = library
	}

	/// Makes a compressed copy of each of `files`, which are in the library. Every question comes before the first
	/// copy is made. A video that already has a copy, or that's already small, is skipped. When a copy fails, the
	/// rest are still made, and then this throws with the names of the ones that failed.
	public func shrink(_ files: [URL], options: Options = Options()) async throws {
		var plans: [ShrinkPlan] = []
		for file in files {
			if let plan = try await plan(for: file, options: options) {
				Self.show(plan)
				plans.append(plan)
			}
		}
		guard !options.isDryRun, !plans.isEmpty else { return }

		try await tools.checkMKVPropEdit()

		// This keeps the Mac awake until the copies are done, since each one can take hours.
		let activity = ProcessInfo.processInfo.beginActivity(
			options: [.userInitiated, .idleSystemSleepDisabled],
			reason: "Compressing videos",
		)
		defer { ProcessInfo.processInfo.endActivity(activity) }

		var failedNames: [String] = []
		for plan in plans {
			do {
				try await makeCopy(plan)
			} catch {
				failedNames.append(plan.source.url.lastPathComponent)
				print("❌ Couldn't compress \(plan.source.url.lastPathComponent)".colorized(foreground: .red))
				print(String(describing: error).split(separator: "\n").map { "  \($0)" }.joined(separator: "\n"))
			}
		}
		guard failedNames.isEmpty else {
			throw RuntimeError((["These videos weren't compressed:"] + failedNames.map { "  \($0)" })
				.joined(separator: "\n"))
		}
	}
}

// MARK: - Supporting Types

extension VideoShrinker {
	/// What to do differently from usual.
	public struct Options: Hashable, Sendable {
		/// The numbers of the audio tracks to keep, or none to work out which ones to keep by listening to them.
		public var audioTracks: [Int]

		/// Whether to compress videos that are already small.
		public var isForced: Bool

		/// Whether to only show what the copies would have, without making them.
		public var isDryRun: Bool

		/// Creates options, which are the usual ones unless others are given.
		public init(audioTracks: [Int] = [], isForced: Bool = false, isDryRun: Bool = false) {
			self.audioTracks = audioTracks
			self.isForced = isForced
			self.isDryRun = isDryRun
		}
	}
}

// MARK: - Private Helpers

extension VideoShrinker {
	/// Plans the compressed copy of `file`, asking the user which audio tracks to keep when that isn't clear. Returns
	/// `nil`, after saying why, when the video should be skipped.
	private func plan(for file: URL, options: Options) async throws -> ShrinkPlan? {
		let name = file.lastPathComponent
		let destination = ShrinkPlan.destination(for: file)
		guard !Self.fileExists(destination) else {
			print("⏭️ \(name) already has a compressed copy.")
			return nil
		}

		let source = try await tools.videoFile(at: file)
		guard let mainTrack = source.mainAudioTrack else {
			throw RuntimeError("\(name) has no audio.")
		}

		// The size and bit rate don't depend on the audio, so a small video is skipped before listening to it.
		let everyTrack = source.audioTracks.map(\.index)
		let everyTrackPlan = try AudioPlan(keeping: everyTrack, of: source.audioTracks, mainTrack: mainTrack)
		guard options.isForced || !ShrinkPlan(source: source, audio: everyTrackPlan).isAlreadySmall else {
			print("⏭️ \(name) is already small. To compress it anyway, pass --force.")
			return nil
		}

		if !options.audioTracks.isEmpty {
			let audio = try AudioPlan(keeping: options.audioTracks, of: source.audioTracks, mainTrack: mainTrack)
			return ShrinkPlan(source: source, audio: audio)
		}

		Self.showStatus("👂 Listening to \(name)")
		defer { Terminal.clearLine() }
		let heardTracks = try await AudioListener(tools: tools, models: models).heardTracks(in: source)
		switch AudioPlan.decision(for: heardTracks, mainTrack: mainTrack) {
			case let .decided(audio):
				return ShrinkPlan(source: source, audio: audio)
			case let .undecided(reason):
				Terminal.clearLine()
				let question = TrackQuestion(fileName: name, reason: reason, tracks: heardTracks)
				let audio = try AudioPlan(keeping: chooseTracks(question), of: source.audioTracks, mainTrack: mainTrack)
				return ShrinkPlan(source: source, audio: audio)
		}
	}

	/// Makes the copy that `plan` describes in the library's inbox, checks it, and moves it beside the original.
	private func makeCopy(_ plan: ShrinkPlan) async throws {
		let name = plan.destination.lastPathComponent
		// Jellyfin lists a file that isn't done when it's beside the original.
		let unfinishedCopy = library.inbox.appending(path: name, directoryHint: .notDirectory)
		let unfinishedPath = unfinishedCopy.path(percentEncoded: false)
		guard !Self.fileExists(unfinishedCopy) else {
			throw RuntimeError(
				"\(unfinishedPath) is left from an earlier try. Delete it first, unless another shrink is still writing it."
			)
		}

		let folder = try TemporaryFolder()
		defer { folder.delete() }

		let covers = try await tools.saveCovers(of: plan.source, in: folder.url)
		do {
			var shownPercentage: Int? = nil
			try await tools.runFFmpeg(plan.ffmpegArguments(writingTo: unfinishedCopy)) { seconds in
				let percentage = Int(seconds / plan.source.duration * Self.percentScale)
				guard percentage != shownPercentage else { return }

				shownPercentage = percentage
				Self
					.showStatus(
						"⏳ Compressing \(plan.source.url.lastPathComponent)  \("\(percentage)%", foreground: .yellow)"
					)
			}
			Terminal.clearLine()
		} catch {
			Terminal.clearLine()
			// Ignoring the error here means that a copy that can't be deleted stays in the inbox, and the next try says
			// so.
			try? FileManager.default.removeItem(at: unfinishedCopy)
			throw error
		}

		try await tools.finish(unfinishedCopy, attaching: covers)
		let problems = try await plan.problems(with: tools.videoFile(at: unfinishedCopy))
		guard problems.isEmpty else {
			throw RuntimeError(
				(["The copy isn't right, so it's still at \(unfinishedPath)."] + problems).joined(separator: "\n")
			)
		}
		guard !Self.fileExists(plan.destination) else {
			throw RuntimeError(
				"\(name) was added while the copy was being made, so the copy is still at \(unfinishedPath)."
			)
		}

		try FileManager.default.moveItem(at: unfinishedCopy, to: plan.destination)
		let sizes = [plan.source.url, plan.destination].map(Self.formattedSize(of:)).joined(separator: " to ")
		print("✅ Compressed \(plan.source.url.lastPathComponent) from \(sizes)".colorized(foreground: .green))
	}
}
