import ArgumentParser
import CommandKit
import Foundation

/// Lists the titles on the disc, to tell a movie's feature from its extras, and a TV disc with one title per
/// episode from one with every episode in one title.
struct Info: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Lists the titles on the disc in the drive.",
		discussion: """
			Each row shows a title's number, length, the size of the file MakeMKV makes \
			from the title, number of chapters, the chapters in each of the title's \
			segments, and the source file on the disc. Segments are listed for a DVD title \
			with more than one segment, and on a DVD of TV episodes, each segment with more than \
			one chapter is usually an episode. The longest title is marked, since a \
			movie's feature is usually the longest. \
			Titles shorter than \(MakeMKV.minimumTitleSeconds) seconds are left out. `rip` \
			always asks MakeMKV for that same minimum, so a title has the same number from \
			one run to the next.
			""",
	)

	func run() async throws {
		let disc = try await MakeMKV().readDiscShowingProgress()
		guard !disc.titles.isEmpty else {
			print("⚠️ MakeMKV found no titles on the disc that are long enough to rip.".colorized(foreground: .yellow))
			throw ExitCode.failure
		}

		print(Self.titleTable(for: disc))
	}
}

// MARK: - Static Members

extension Info {
	/// The number of columns at the start of `titleTable(for:)` that hold numbers, which line up on the right.
	private static let numberColumnCount = 4

	/// The titles on `disc` as rows of aligned columns, under a row of column names.
	private static func titleTable(for disc: Disc) -> String {
		let longest = disc.longestTitle
		let rows = [["Title", "Length", "Size", "Chapters", "Segments", "Source", ""]]
			+ disc.titles.map { title in
				[
					String(title.number),
					title.duration.formatted(.time(pattern: .hourMinuteSecond)),
					title.size.formatted(.byteCount(style: .file)),
					String(title.chapterCount),
					Self.segmentList(for: title),
					title.sourceFileName ?? "",
					title == longest ? "longest".colorized(foreground: .green) : "",
				]
			}
		let widths = rows[0].indices.map { column in
			rows.map { $0[column].count }.max() ?? 0
		}
		return rows.map { row in
			row.indices
				.map { column in
					let padding = String(repeating: " ", count: widths[column] - row[column].count)
					return column < numberColumnCount ? padding + row[column] : row[column] + padding
				}
				.joined(separator: "  ")
				.replacing(#/ +$/#, with: "")
		}
		.joined(separator: "\n")
	}

	/// The chapters in each segment of `title`, like "1-4, 5-8, 29", or an empty string when the title has fewer than
	/// two segments.
	private static func segmentList(for title: Disc.Title) -> String {
		guard title.chapterSegments.count > 1 else { return "" }

		return title.chapterSegments
			.map { segment in
				segment.count == 1 ? "\(segment.lowerBound)" : "\(segment.lowerBound)-\(segment.upperBound)"
			}
			.joined(separator: ", ")
	}
}
