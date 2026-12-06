import CommandKit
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
		#expect(disc == expected)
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
		#expect(try String(describing: #require(error)) == expected)
	}
}
