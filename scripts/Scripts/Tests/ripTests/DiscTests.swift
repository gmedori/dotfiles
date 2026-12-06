import CustomDump
import Testing
@testable import rip

struct `Robot line` {
	@Test
	func `reads the kind and the values after it`() throws {
		let line = try #require(RobotLine(#"TINFO:0,9,0,"1:59:48""#))
		#expect(line.kind == "TINFO")
		expectNoDifference(line.fields, ["0", "9", "0", "1:59:48"])
	}

	@Test
	func `keeps commas inside quotes`() throws {
		let line = try #require(RobotLine(#"CINFO:2,0,"Pikachu, I Choose You""#))
		expectNoDifference(line.fields, ["2", "0", "Pikachu, I Choose You"])
	}

	@Test
	func `keeps a quote escaped with a backslash`() throws {
		let line = try #require(RobotLine(#"MSG:5010,0,0,"Failed to open \"Hoth\"","%1""#))
		expectNoDifference(line.fields, ["5010", "0", "0", #"Failed to open "Hoth""#, "%1"])
	}

	@Test
	func `reads nothing from a line without a kind`() {
		#expect(RobotLine("This application version is too old") == nil)
	}
}

struct `Disc from robot output` {
	@Test
	func `reads the disc's name and each title`() throws {
		let disc = try Disc(robotOutput: Self.movieDisc)
		let expected = Disc(
			name: "Star Wars",
			titles: [
				Disc.Title(
					number: 0,
					duration: .seconds(2 * 3600 + 1 * 60 + 15),
					size: 32_212_254_720,
					chapterCount: 28,
					outputFileName: "Star_Wars_t00.mkv",
					sourceFileName: "00800.mpls",
				),
				Disc.Title(
					number: 1,
					duration: .seconds(4 * 60 + 12),
					size: 912_261_120,
					chapterCount: 0,
					outputFileName: "Star_Wars_t01.mkv",
					sourceFileName: "00051.m2ts",
				),
			],
		)
		expectNoDifference(disc, expected)
	}

	@Test
	func `picks the longest title`() throws {
		let disc = try Disc(robotOutput: Self.movieDisc)
		#expect(disc.longestTitle?.number == 0)
	}

	@Test
	func `falls back to the volume name when the disc has no name`() throws {
		let disc = try Disc(robotOutput: #"CINFO:32,0,"POKEMON_S4_D1""#)
		#expect(disc.name == "POKEMON_S4_D1")
		#expect(disc.titles.isEmpty)
	}

	@Test
	func `reads the chapters in each of a DVD title's segments`() throws {
		let output = """
			TINFO:0,8,0,"9"
			TINFO:0,9,0,"1:06:00"
			TINFO:0,11,0,"3221225472"
			TINFO:0,26,0,"1-4,5-8,9"
			TINFO:0,27,0,"Pikachu_t00.mkv"
			"""
		let disc = try Disc(robotOutput: output)
		let expected = [1 ... 4, 5 ... 8, 9 ... 9]
		let got = try #require(disc.titles.first).chapterSegments
		expectNoDifference(got, expected)
	}

	@Test(
		arguments: [
			"600,601,602",
			"1-4,6-9",
			"1-4,5-8",
			"5-8,1-4,9",
			"4-1,5-9",
			"1-4,five",
		]
	)
	func `leaves out a segment map that doesn't list the chapters in order`(segmentsMap: String) throws {
		let output = """
			TINFO:0,8,0,"9"
			TINFO:0,9,0,"1:06:00"
			TINFO:0,11,0,"3221225472"
			TINFO:0,26,0,"\(segmentsMap)"
			TINFO:0,27,0,"Pikachu_t00.mkv"
			"""
		let disc = try Disc(robotOutput: output)
		#expect(try #require(disc.titles.first).chapterSegments.isEmpty)
	}

	@Test
	func `fails when a title has no duration`() {
		let output = """
			TCOUNT:1
			TINFO:0,11,0,"912261120"
			TINFO:0,27,0,"Hoth_t00.mkv"
			"""
		#expect(throws: (any Error).self) {
			try Disc(robotOutput: output)
		}
	}

	@Test
	func `fails when a duration isn't hours, minutes, and seconds`() {
		let output = """
			TINFO:0,9,0,"4:12"
			TINFO:0,11,0,"912261120"
			TINFO:0,27,0,"Hoth_t00.mkv"
			"""
		#expect(throws: (any Error).self) {
			try Disc(robotOutput: output)
		}
	}
}

// MARK: - Static Members

extension `Disc from robot output` {
	/// What `makemkvcon -r info` prints for a Blu-ray with a feature and one extra, written from MakeMKV's
	/// documented format.
	static let movieDisc = """
		MSG:1005,0,1,"MakeMKV v1.18.1 darwin(arm64-release) started","%1 started","MakeMKV v1.18.1 darwin(arm64-release)"
		DRV:0,2,999,12,"BD-RE PLDS DH-12E3S","Star Wars","/dev/rdisk4"
		TCOUNT:2
		CINFO:1,6209,"Blu-ray disc"
		CINFO:2,0,"Star Wars"
		CINFO:32,0,"STAR_WARS"
		TINFO:0,2,0,"Star Wars"
		TINFO:0,8,0,"28"
		TINFO:0,9,0,"2:01:15"
		TINFO:0,10,0,"30.0 GB"
		TINFO:0,11,0,"32212254720"
		TINFO:0,16,0,"00800.mpls"
		TINFO:0,27,0,"Star_Wars_t00.mkv"
		SINFO:0,0,1,6201,"Video"
		SINFO:0,0,5,0,"V_MPEG4/ISO/AVC"
		TINFO:1,2,0,"Star Wars"
		TINFO:1,9,0,"0:04:12"
		TINFO:1,10,0,"870.0 MB"
		TINFO:1,11,0,"912261120"
		TINFO:1,16,0,"00051.m2ts"
		TINFO:1,27,0,"Star_Wars_t01.mkv"
		MSG:5011,0,0,"Operation successfully completed","Operation successfully completed"
		"""
}
