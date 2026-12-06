import Foundation

/// A pattern for naming an episode's file, with `%n` where the episode number goes, like `Pokemon S04E%n.mkv`.
public struct EpisodeNameFormat: Hashable, Sendable {
	/// The pattern, with `%n` where the episode number goes.
	public var pattern: String

	/// Creates a format from `pattern`, which has `%n` where the episode number goes.
	public init(_ pattern: String) {
		self.pattern = pattern
	}

	/// The name of episode `episodeNumber`'s file. The number is padded to two digits through episode 100, and to
	/// four digits after it.
	public func name(forEpisode episodeNumber: UInt) -> String {
		let digits = episodeNumber <= Self.lastTwoDigitEpisode ? Self.shortDigits : Self.longDigits
		let number = episodeNumber.formatted(
			.number
				.precision(.integerLength(digits))
				.grouping(.never)
		)
		return pattern.replacingOccurrences(of: "%n", with: number)
	}
}

// MARK: - Static Members

extension EpisodeNameFormat {
	/// The last episode whose number is padded to `shortDigits`.
	private static let lastTwoDigitEpisode: UInt = 100

	/// The number of digits an episode number through `lastTwoDigitEpisode` is padded to.
	private static let shortDigits = 2

	/// The number of digits an episode number after `lastTwoDigitEpisode` is padded to.
	private static let longDigits = 4
}
