import ArgumentParser

/// A title to rip as one of a movie's extras, written on the command line as `number:kind` or `number:kind:name`.
struct Extra: Hashable, Sendable {
	/// The title's number, as `rip info` shows it.
	var titleNumber: Int

	/// What kind of extra the title is, which decides the suffix Jellyfin reads.
	var kind: Kind

	/// The name Jellyfin shows for the extra, or `nil` to name it for its title number.
	var name: String? = nil

	/// The name of the extra's file, which ends in its kind's suffix, like `How to Draw a Dragon-featurette.mkv`.
	var fileName: String {
		"\(name ?? "Title \(titleNumber)")-\(kind.rawValue).mkv"
	}
}

// MARK: - Supporting Types

extension Extra {
	/// A kind of extra that Jellyfin recognizes by the suffix of its file name.
	enum Kind: String, CaseIterable, Sendable, ExpressibleByArgument {
		case behindthescenes
		case deleted
		case featurette
		case interview
		case scene
		case short
		case trailer
		case clip
		case extra
	}
}

// MARK: - Extra + ExpressibleByArgument

extension Extra: ExpressibleByArgument {
	init?(argument: String) {
		let parts = argument.split(separator: ":", maxSplits: Self.separatorCount, omittingEmptySubsequences: false)
		guard
			parts.count >= Self.minimumPartCount,
			let titleNumber = Int(parts[0]),
			let kind = Kind(rawValue: String(parts[1]))
		else {
			return nil
		}

		let name = parts.dropFirst(Self.minimumPartCount).first.map(String.init)
		guard name?.isEmpty != true, name?.contains("/") != true else { return nil }

		self.init(titleNumber: titleNumber, kind: kind, name: name)
	}
}

// MARK: - Static Members

extension Extra {
	/// The number of parts in an extra written without a name, `number:kind`.
	private static let minimumPartCount = 2

	/// The number of colons that separate an extra's parts. Colons after them are part of the name.
	private static let separatorCount = 2
}
