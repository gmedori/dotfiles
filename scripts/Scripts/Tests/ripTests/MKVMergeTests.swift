import ChapterSplitting
import CommandKit
import CustomDump
import Foundation
import Testing
@testable import rip

struct `MKVMerge split` {
	let mkvmerge: StandInMKVMerge
	let rippedFile: URL

	init() throws {
		self.mkvmerge = try StandInMKVMerge()
		self.rippedFile = mkvmerge.directory.appending(path: "Pikachu_t00.mkv", directoryHint: .notDirectory)
	}

	@Test
	func `reports how far along the split is and which file it's writing`() async throws {
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 2)
		var got: [MKVMerge.Progress] = []
		_ = try await MKVMerge(executable: mkvmerge.executable)
			.split(rippedFile, at: split, in: mkvmerge.directory) { progress in
				got.append(progress)
			}
		let expected = [
			MKVMerge.Progress(fileNumber: 1, fraction: 0.5),
			MKVMerge.Progress(fileNumber: 2, fraction: 0.5),
			MKVMerge.Progress(fileNumber: 2, fraction: 1),
		]
		expectNoDifference(got, expected)
	}

	@Test
	func `returns mkvmerge's warnings when the split finishes with warnings`() async throws {
		let warningMKVMerge = try StandInMKVMerge(status: 1)
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 2)
		let got = try await MKVMerge(executable: warningMKVMerge.executable)
			.split(rippedFile, at: split, in: warningMKVMerge.directory) { _ in }
		#expect(got == ["Invalid chapter number '9' for '--split'."])
	}

	@Test
	func `fails with mkvmerge's errors`() async throws {
		let failingMKVMerge = try StandInMKVMerge(status: 2)
		let split = EpisodeSplit(firstChapter: 1, chaptersPerEpisode: 4, episodeCount: 2)
		let error = try await #require(throws: RuntimeError.self) {
			try await MKVMerge(executable: failingMKVMerge.executable)
				.split(rippedFile, at: split, in: failingMKVMerge.directory) { _ in }
		}
		let expected = """
			mkvmerge couldn't split \(rippedFile.path(percentEncoded: false)). The rip is still there.
			  The file '\(rippedFile.path(percentEncoded: false))' could not be opened for reading.
			"""
		expectNoDifference(error.description, expected)
	}
}
