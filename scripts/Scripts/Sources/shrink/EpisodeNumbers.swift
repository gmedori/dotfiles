import ArgumentParser

/// Episode numbers written on the command line as a list of numbers and ranges, like `1-4,7`.
struct EpisodeNumbers: Hashable, Sendable {
	/// The numbers in the list.
	var numbers: Set<Int>
}

// MARK: - EpisodeNumbers + ExpressibleByArgument

extension EpisodeNumbers: ExpressibleByArgument {
	init?(argument: String) {
		var numbers: Set<Int> = []
		for part in argument.split(separator: ",", omittingEmptySubsequences: false) {
			guard
				let match = part.wholeMatch(of: #/\s*(?<first>\d+)(?:-(?<last>\d+))?\s*/#),
				let first = Int(match.first),
				let last = match.last.map({ Int($0) }) ?? first,
				first <= last
			else {
				return nil
			}

			numbers.formUnion(first ... last)
		}
		self.init(numbers: numbers)
	}
}
