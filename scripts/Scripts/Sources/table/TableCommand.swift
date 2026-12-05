import ArgumentParser
import Foundation

@main
struct TableCommand: ParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "table",
		abstract: "Draw tab-separated rows from standard input as a table with box-drawing characters",
		discussion: """
			Each line of input is a row, and tabs separate its cells. Every column is as \
			wide as its widest cell, and a row with fewer cells than the others gets empty \
			cells at its end. An empty line draws a rule between the rows around it. Rules \
			before the first row or after the last are dropped, and empty lines in a row \
			draw one rule. Input with no cells prints nothing.

			The `markdown` style always treats the first row as the header, since a Markdown \
			table needs one, and draws no rules between rows, since Markdown can't show them.

			  printf 'README.md\\t+12\\t-3\\n' | table --align left,right,right

			SKILLS
			  commit  `Skills/commit/SKILL.md` in the vault pipes each new commit's
			          `git show --numstat` through `table` to show the files it changed,
			          so update it along with any change to the options or output.
			""",
	)

	@Option(
		help: ArgumentHelp(
			"""
			How each column lines up, as a comma-separated list of `left` and `right`. Columns past the end of \
			the list line up on the left.
			""",
			valueName: "alignments",
		),
		transform: TableCommand.alignments(from:),
	)
	var align: [Table.Alignment] = []

	@Flag(help: "Draw a rule under the first row, which holds the column names")
	var header = false

	@Option(help: "The characters to draw the table with")
	var style: Table.Style = .rounded

	func run() throws {
		guard let input = String(bytes: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) else {
			throw ValidationError("Standard input isn't UTF-8 text.")
		}

		let table = Table(
			lines: Table.lines(fromTabSeparated: input),
			alignments: align,
			hasHeader: header,
			style: style,
		)
		print(table.render(), terminator: "")
	}
}

// MARK: - Static Members

extension TableCommand {
	/// Reads a comma-separated list of alignments, like `left,right,right`.
	static func alignments(from list: String) throws -> [Table.Alignment] {
		try list.split(separator: ",").map { name in
			let name = name.trimmingCharacters(in: .whitespaces)
			guard let alignment = Table.Alignment(rawValue: name) else {
				let names = Table.Alignment.allCases.map(\.rawValue).joined(separator: " or ")
				throw ValidationError("Unknown alignment '\(name)'. Use \(names).")
			}

			return alignment
		}
	}
}

// MARK: - Table.Style + ExpressibleByArgument

extension Table.Style: ExpressibleByArgument {}
