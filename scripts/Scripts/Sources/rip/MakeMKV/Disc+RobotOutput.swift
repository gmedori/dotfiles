import CommandKit

extension Disc {
	/// Reads a disc from what `makemkvcon -r info` printed. Throws when a title is missing an attribute that
	/// `rip` needs, or has one it can't read.
	init(robotOutput: String) throws {
		var discAttributes: [Int: String] = [:]
		var titleAttributes: [Int: [Int: String]] = [:]
		for line in robotOutput.split(whereSeparator: \.isNewline).compactMap(RobotLine.init) {
			switch line.kind {
				case "CINFO":
					// A `CINFO` line is `CINFO:attribute,code,value`.
					guard
						line.fields.count == Self.discFieldCount,
						let attribute = Int(line.fields[0])
					else {
						continue
					}

					discAttributes[attribute] = line.fields.last
				case "TINFO":
					// A `TINFO` line is `TINFO:title,attribute,code,value`.
					guard
						line.fields.count == Self.titleFieldCount,
						let title = Int(line.fields[0]),
						let attribute = Int(line.fields[1])
					else {
						continue
					}

					titleAttributes[title, default: [:]][attribute] = line.fields.last
				default:
					continue
			}
		}

		self.name = discAttributes[Attribute.name] ?? discAttributes[Attribute.volumeName] ?? ""
		self.titles = try titleAttributes.keys.sorted().map { number in
			try Title(number: number, attributes: titleAttributes[number, default: [:]])
		}
	}
}

// MARK: - Supporting Types

extension Disc {
	/// The IDs MakeMKV gives the attributes `rip` reads, from `ap_ItemAttributeId` in MakeMKV's `apdefs.h`.
	enum Attribute {
		/// The name of a disc or title.
		static let name = 2

		/// The number of chapters in a title.
		static let chapterCount = 8

		/// How long a title plays, as `h:mm:ss`.
		static let duration = 9

		/// The size of the file a title makes, in bytes.
		static let diskSizeBytes = 11

		/// The file on the disc a title comes from.
		static let sourceFileName = 16

		/// The name of the file MakeMKV rips a title to.
		static let outputFileName = 27

		/// The name of the disc's volume.
		static let volumeName = 32
	}
}

// MARK: - Static Members

extension Disc {
	/// The number of values on a `CINFO` line.
	private static let discFieldCount = 3

	/// The number of values on a `TINFO` line.
	private static let titleFieldCount = 4
}

extension Disc.Title {
	/// Creates title `number` from the attributes MakeMKV reported for it, keyed by attribute ID.
	fileprivate init(number: Int, attributes: [Int: String]) throws {
		guard let duration = attributes[Disc.Attribute.duration].flatMap(Self.duration(from:)) else {
			throw RuntimeError("MakeMKV didn't report how long title \(number) is.")
		}
		guard let size = attributes[Disc.Attribute.diskSizeBytes].flatMap({ Int64($0) }) else {
			throw RuntimeError("MakeMKV didn't report the size of title \(number).")
		}
		guard let outputFileName = attributes[Disc.Attribute.outputFileName] else {
			throw RuntimeError("MakeMKV didn't report which file title \(number) would be ripped to.")
		}

		self.number = number
		self.duration = duration
		self.size = size
		// MakeMKV leaves out the chapter count of a title with no chapters.
		self.chapterCount = attributes[Disc.Attribute.chapterCount].flatMap { Int($0) } ?? 0
		self.outputFileName = outputFileName
		self.sourceFileName = attributes[Disc.Attribute.sourceFileName]
	}

	/// Reads a duration written as `h:mm:ss`, or returns `nil` when `text` isn't one.
	private static func duration(from text: String) -> Duration? {
		let parts = text.split(separator: ":", omittingEmptySubsequences: false)
		let numbers = parts.compactMap { Int($0) }
		guard parts.count == Self.durationPartCount, numbers.count == parts.count else { return nil }

		return .seconds(numbers.reduce(0) { $0 * Self.secondsPerMinute + $1 })
	}

	/// The number of parts in a duration written as `h:mm:ss`.
	private static let durationPartCount = 3

	/// The number of minutes in an hour, and of seconds in a minute.
	private static let secondsPerMinute = 60
}
