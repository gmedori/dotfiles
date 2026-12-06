import CommandKit

/// A disc in the drive, as MakeMKV reads it.
struct Disc: Hashable, Sendable {
	/// The disc's name.
	var name: String

	/// The titles at least `MakeMKV.minimumTitleSeconds` long, in order of their numbers.
	var titles: [Title]

	/// The longest title, which is a movie's feature unless the disc is unusual.
	var longestTitle: Title? {
		titles.max { $0.duration < $1.duration }
	}

	/// Title `number`, or an error saying the disc has no such title.
	func title(_ number: Int) throws -> Title {
		guard let title = titles.first(where: { $0.number == number }) else {
			throw RuntimeError("\(name) has no title \(number). Run `rip info` to list the disc's titles.")
		}

		return title
	}
}

// MARK: - Supporting Types

extension Disc {
	/// A title on the disc, which MakeMKV rips to one file.
	struct Title: Hashable, Sendable {
		/// The title's number, counted from 0 across the titles MakeMKV keeps.
		var number: Int

		/// How long the title plays.
		var duration: Duration

		/// The size of the file MakeMKV makes from the title, in bytes.
		var size: Int64

		/// The number of chapters in the title.
		var chapterCount: Int

		/// The name of the file MakeMKV rips the title to, like `Trolls_t01.mkv`.
		var outputFileName: String

		/// The file on the disc the title comes from, like `00800.mpls` on a Blu-ray.
		var sourceFileName: String? = nil

		/// The chapters in each of the title's segments, in order, like `1 ... 4` for a segment of chapters 1 to 4.
		/// It's empty unless MakeMKV's segment map lists every chapter of the title in order, as it does on a DVD
		/// whose cells are its chapters. On a Blu-ray, the map lists clip files instead.
		var chapterSegments: [ClosedRange<Int>] = []
	}
}
