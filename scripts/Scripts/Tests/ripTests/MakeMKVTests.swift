import CommandKit
import CustomDump
import Foundation
import Testing
@testable import rip

struct `MakeMKV disc info` {
	@Test
	func `asks makemkvcon for the first disc's titles at the minimum length`() async throws {
		let makemkvcon = try StandInMakeMKV(output: #"CINFO:2,0,"Hoth""#)
		_ = try await makemkvcon.makeMKV.discInfo()
		#expect(try makemkvcon.arguments() == "-r --minlength=120 info disc:0")
	}

	@Test
	func `refuses to read the disc while MakeMKV's app is open`() async throws {
		let makemkvcon = try StandInMakeMKV(output: #"CINFO:2,0,"Hoth""#)
		try makemkvcon.openApp()
		await #expect(throws: (any Error).self) {
			try await makemkvcon.makeMKV.discInfo()
		}
		#expect(try makemkvcon.calls().isEmpty)
	}

	@Test
	func `reads the disc from what makemkvcon prints`() async throws {
		let makemkvcon = try StandInMakeMKV(
			output: """
				CINFO:2,0,"Hoth"
				TINFO:0,9,0,"0:22:30"
				TINFO:0,11,0,"1073741824"
				TINFO:0,27,0,"Hoth_t00.mkv"
				"""
		)
		let disc = try await makemkvcon.makeMKV.discInfo()
		let expected = Disc(
			name: "Hoth",
			titles: [Disc.Title(
				number: 0,
				duration: .seconds(22 * 60 + 30),
				size: 1_073_741_824,
				chapterCount: 0,
				outputFileName: "Hoth_t00.mkv",
			)],
		)
		expectNoDifference(disc, expected)
	}

	@Test
	func `fails with MakeMKV's last messages when makemkvcon fails`() async throws {
		let makemkvcon = try StandInMakeMKV(
			output: """
				MSG:1005,0,1,"MakeMKV started","%1 started","MakeMKV"
				MSG:5010,0,0,"Failed to open disc","Failed to open disc"
				""",
			status: 1,
		)
		let error = await #expect(throws: (any Error).self) {
			try await makemkvcon.makeMKV.discInfo()
		}
		let expected = """
			makemkvcon failed.
			  MakeMKV started
			  Failed to open disc
			"""
		let got = try String(describing: #require(error))
		expectNoDifference(got, expected)
	}
}

struct `MakeMKV rip` {
	@Test
	func `reports each operation's progress under its name`() async throws {
		let makemkvcon = try StandInMakeMKV(output: #"TINFO:0,27,0,"Hoth_t00.mkv""#)
		let folder = makemkvcon.directory.appending(path: "rips", directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		let title = Disc.Title(
			number: 0,
			duration: .seconds(22 * 60 + 30),
			size: 1_073_741_824,
			chapterCount: 0,
			outputFileName: "Hoth_t00.mkv",
		)
		var got: [MakeMKV.Progress] = []
		_ = try await makemkvcon.makeMKV.rip(title, into: folder) { got.append($0) }
		let expected = [
			MakeMKV.Progress(operation: nil, fraction: 0),
			MakeMKV.Progress(operation: "Opening Blu-ray disc", fraction: 0.5),
			MakeMKV.Progress(operation: "Saving to MKV file", fraction: 0),
			MakeMKV.Progress(operation: "Saving to MKV file", fraction: 1),
		]
		expectNoDifference(got, expected)
	}
}

struct `MakeMKV eject` {
	let makemkvcon: StandInMakeMKV

	init() throws {
		self.makemkvcon = try StandInMakeMKV(output: "")
	}

	@Test
	func `force-unmounts the disc that drutil lists, then ejects it`() async throws {
		try await makemkvcon.makeMKV.ejectDisc()
		#expect(try makemkvcon.diskutilCalls() == ["unmountDisk force /dev/disk6"])
		#expect(try makemkvcon.drutilCalls() == ["status", "eject"])
	}

	@Test
	func `fails when the drive has no disc`() async throws {
		try makemkvcon.emptyDrive()
		await #expect(throws: (any Error).self) {
			try await makemkvcon.makeMKV.ejectDisc()
		}
		#expect(try makemkvcon.diskutilCalls().isEmpty)
		#expect(try makemkvcon.drutilCalls() == ["status"])
	}
}
