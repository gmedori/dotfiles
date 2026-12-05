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
			  table   `Skills/table/SKILL.md` in the vault has agents read `table --skill`
			          to learn the tool, so keep that text current with the options.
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

	@Flag(help: "Print instructions for coding agents on drawing tables with `table`, then exit")
	var skill = false

	func run() throws {
		guard !skill else {
			print(Self.skillInstructions, terminator: "")
			return
		}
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
	/// What `--skill` prints, written for a coding agent that has never used `table`.
	static let skillInstructions = """
		# Drawing tables with `table`

		`table` draws rows of values as a table with box-drawing characters. Use it whenever you show tabular \
		data in chat or a terminal, so the columns line up without your counting spaces. Run it by its full \
		path, `$HOME/dotfiles/scripts/bin/table`, since your shell may not have that folder on `PATH`.

		## Input

		`table` reads standard input. Each line is a row, and a tab separates one cell from the next. Build the \
		input with `printf`, `awk`, or another command, and never pad cells with spaces yourself. A row with \
		fewer cells than the widest row gets empty cells at its end.

		An empty line draws a rule between the rows around it, to separate groups of rows. A rule before the \
		first row or after the last is dropped, and empty lines in a row draw one rule. A line holding only a \
		tab is a row of empty cells, not a rule.

		A cell can't contain a tab or a newline, so replace them before piping text in. Column widths count \
		characters, so emoji and other wide characters throw the borders off.

		## Options

		- `--align left,right,…` sets how each column lines up, in order. Columns past the end of the list \
		line up on the left. Line up numbers on the right.
		- `--header` treats the first row as column names and draws a rule under it. Leave it off when the \
		values explain themselves.
		- `--style` picks the characters the table is drawn with. `rounded` is the default, and the user \
		chooses any other.
		  - `square` and `rounded` draw light lines, with square or rounded corners.
		  - `heavy` and `double` draw heavy or double lines.
		  - `mixed` draws a heavy outer border and header rule, with light lines inside.
		  - `minimal` draws no border, with two spaces between columns and light rules.
		  - `markdown` draws a Markdown table for pasting into a note. It always treats the first row as \
		  the header, since a Markdown table needs one, and draws no rules between rows, since Markdown \
		  can't show them.

		## Output

		`table` prints the table, ending in a newline, and prints nothing when the input has no cells. Paste \
		its output into chat inside a code block, so it stays in a monospaced font, and never retype or edit \
		the box characters. Write a `markdown` table into a note as it is, outside a code block. A bad option \
		prints an error and exits with status 64.

		## Example

		```sh
		printf 'Name\\tCount\\nREADME.md\\t12\\nSources/main.swift\\t3\\n' | \\
		  "$HOME/dotfiles/scripts/bin/table" --header --align left,right
		```

		```
		╭────────────────────┬───────╮
		│ Name               │ Count │
		├────────────────────┼───────┤
		│ README.md          │    12 │
		│ Sources/main.swift │     3 │
		╰────────────────────┴───────╯
		```

		"""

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
