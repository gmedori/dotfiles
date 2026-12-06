import ArgumentParser
import CommandKit
import Foundation

/// Lists the titles on the disc, to tell a movie's feature from its extras, and a TV disc with one title per
/// episode from one with every episode in one title.
struct Info: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Lists the titles on the disc in the drive.",
		discussion: """
			Each title shows its number, how long it plays, the size of the file MakeMKV \
			makes from it, its number of chapters, and the file on the disc it comes from. \
			The longest title is marked, since it's usually a movie's feature. Titles \
			shorter than \(MakeMKV.minimumTitleSeconds) seconds are \
			left out. `rip` always asks MakeMKV for that same minimum, so a title keeps \
			its number from one run to the next.
			""",
	)

	func run() async throws {
		let loading = Terminal.echoLoadingText(prefix: "Reading the disc ")
		let disc: Disc
		do {
			disc = try await MakeMKV().discInfo()
		} catch {
			loading.cancel()
			await loading.value
			throw error
		}
		loading.cancel()
		await loading.value

		guard !disc.titles.isEmpty else {
			print("MakeMKV found no titles on \(disc.name) that are long enough to rip.")
			throw ExitCode.failure
		}

		print(disc.name.colorized(foreground: .cyan))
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
		let rows = [["Title", "Length", "Size", "Chapters", "Source", ""]]
			+ disc.titles.map { title in
				[
					String(title.number),
					title.duration.formatted(.time(pattern: .hourMinuteSecond)),
					title.size.formatted(.byteCount(style: .file)),
					String(title.chapterCount),
					title.sourceFileName ?? "",
					title == longest ? "longest" : "",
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
}
