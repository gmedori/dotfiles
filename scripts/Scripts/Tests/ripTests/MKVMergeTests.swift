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
		try await MKVMerge(executable: mkvmerge.executable)
			.split(rippedFile, at: split, in: mkvmerge.directory) { fraction in
				got.append(fraction)
			}
		let expected = [
			MKVMerge.Progress(fileNumber: 1, fraction: 0.5),
			MKVMerge.Progress(fileNumber: 2, fraction: 0.5),
			MKVMerge.Progress(fileNumber: 2, fraction: 1),
		]
		expectNoDifference(got, expected)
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
