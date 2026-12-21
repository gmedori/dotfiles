import ArgumentParser
import CustomDump
import Testing
@testable import shrink

struct `Shrink arguments` {
	@Test
	func `reads episode numbers and ranges`() {
		expectNoDifference(EpisodeNumbers(argument: "1-4,7")?.numbers, [1, 2, 3, 4, 7])
		expectNoDifference(EpisodeNumbers(argument: "9")?.numbers, [9])
		for argument in ["", "1-", "4-1", "1,,2", "Pikachu"] {
			#expect(EpisodeNumbers(argument: argument) == nil, "\(argument)")
		}
	}

	@Test
	func `reads track numbers separated by commas`() throws {
		try expectNoDifference(Shrink.trackNumbers("2,3, 4"), [2, 3, 4])
		for text in ["", "2,", "two", "-1"] {
			#expect(throws: (any Error).self, "\(text)") {
				try Shrink.trackNumbers(text)
			}
		}
	}

	@Test
	func `takes several movies, or one show with a season`() throws {
		_ = try Shrink.parse(["Hoth (1980)", "Endor (1983)"])
		_ = try Shrink.parse(["Pokemon", "--season", "4", "--episodes", "1-4"])
		for arguments in [[], ["Pokemon", "Digimon", "--season", "4"], ["Pokemon", "--episodes", "1-4"]] {
			#expect(throws: (any Error).self, "\(arguments)") {
				try Shrink.parse(arguments)
			}
		}
	}
}
