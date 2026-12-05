import Testing
@testable import table

struct `Table drawing` {
	@Test
	func `draws each column as wide as its widest cell, with rounded corners`() {
		let table = Table(lines: [.row(["Pikachu", "25"]), .row(["Bulbasaur", "1"])])
		let expected = """
			╭───────────┬────╮
			│ Pikachu   │ 25 │
			│ Bulbasaur │ 1  │
			╰───────────┴────╯

			"""
		let got = table.render()
		#expect(got == expected)
	}

	@Test
	func `lines up columns on the right when asked`() {
		let table = Table(lines: [.row(["Pikachu", "+25"]), .row(["Bulbasaur", "+1"])], alignments: [.left, .right])
		let expected = """
			╭───────────┬─────╮
			│ Pikachu   │ +25 │
			│ Bulbasaur │  +1 │
			╰───────────┴─────╯

			"""
		let got = table.render()
		#expect(got == expected)
	}

	@Test
	func `draws a rule under the header`() {
		let table = Table(lines: [.row(["Name", "Number"]), .row(["Mew", "151"])], hasHeader: true)
		let expected = """
			╭──────┬────────╮
			│ Name │ Number │
			├──────┼────────┤
			│ Mew  │ 151    │
			╰──────┴────────╯

			"""
		let got = table.render()
		#expect(got == expected)
	}

	@Test
	func `skips the rule when the header is the only row`() {
		let table = Table(lines: [.row(["Name"])], hasHeader: true)
		let expected = """
			╭──────╮
			│ Name │
			╰──────╯

			"""
		let got = table.render()
		#expect(got == expected)
	}

	@Test
	func `fills short rows with empty cells`() {
		let table = Table(lines: [.row(["Charmander", "Fire"]), .row(["Missingno"])])
		let expected = """
			╭────────────┬──────╮
			│ Charmander │ Fire │
			│ Missingno  │      │
			╰────────────┴──────╯

			"""
		let got = table.render()
		#expect(got == expected)
	}

	@Test
	func `draws a rule between the rows around one`() {
		let table = Table(lines: [.row(["Squirtle"]), .rule, .row(["Wartortle"])])
		let expected = """
			╭───────────╮
			│ Squirtle  │
			├───────────┤
			│ Wartortle │
			╰───────────╯

			"""
		let got = table.render()
		#expect(got == expected)
	}

	@Test
	func `draws one rule for rules in a row and none at the edges`() {
		let table = Table(lines: [.rule, .row(["Oddish"]), .rule, .rule, .row(["Gloom"]), .rule])
		let expected = """
			╭────────╮
			│ Oddish │
			├────────┤
			│ Gloom  │
			╰────────╯

			"""
		let got = table.render()
		#expect(got == expected)
	}

	@Test
	func `draws one rule when a rule follows the header`() {
		let table = Table(lines: [.row(["Name"]), .rule, .row(["Dratini"])], hasHeader: true)
		let expected = """
			╭─────────╮
			│ Name    │
			├─────────┤
			│ Dratini │
			╰─────────╯

			"""
		let got = table.render()
		#expect(got == expected)
	}

	@Test
	func `draws nothing without cells`() {
		#expect(Table(lines: []).render().isEmpty)
		#expect(Table(lines: [.rule]).render().isEmpty)
	}
}

struct `Table styles` {
	/// A header, two rows, and a rule between them, which every style test draws.
	private static let lines: [Table.Line] = [
		.row(["Name", "No."]),
		.row(["Mew|2", "151"]),
		.rule,
		.row(["Mewtwo", "150"]),
	]

	private static func render(_ style: Table.Style) -> String {
		Table(lines: lines, alignments: [.left, .right], hasHeader: true, style: style).render()
	}

	@Test
	func `square draws light lines with square corners`() {
		let expected = """
			┌────────┬─────┐
			│ Name   │ No. │
			├────────┼─────┤
			│ Mew|2  │ 151 │
			├────────┼─────┤
			│ Mewtwo │ 150 │
			└────────┴─────┘

			"""
		let got = Self.render(.square)
		#expect(got == expected)
	}

	@Test
	func `heavy draws heavy lines`() {
		let expected = """
			┏━━━━━━━━┳━━━━━┓
			┃ Name   ┃ No. ┃
			┣━━━━━━━━╋━━━━━┫
			┃ Mew|2  ┃ 151 ┃
			┣━━━━━━━━╋━━━━━┫
			┃ Mewtwo ┃ 150 ┃
			┗━━━━━━━━┻━━━━━┛

			"""
		let got = Self.render(.heavy)
		#expect(got == expected)
	}

	@Test
	func `double draws double lines`() {
		let expected = """
			╔════════╦═════╗
			║ Name   ║ No. ║
			╠════════╬═════╣
			║ Mew|2  ║ 151 ║
			╠════════╬═════╣
			║ Mewtwo ║ 150 ║
			╚════════╩═════╝

			"""
		let got = Self.render(.double)
		#expect(got == expected)
	}

	@Test
	func `mixed draws a heavy border and header rule with light lines inside`() {
		let expected = """
			┏━━━━━━━━┯━━━━━┓
			┃ Name   │ No. ┃
			┣━━━━━━━━┿━━━━━┫
			┃ Mew|2  │ 151 ┃
			┠────────┼─────┨
			┃ Mewtwo │ 150 ┃
			┗━━━━━━━━┷━━━━━┛

			"""
		let got = Self.render(.mixed)
		#expect(got == expected)
	}

	@Test
	func `minimal draws no border and spaces between columns`() {
		let expected = """
			Name    No.
			──────  ───
			Mew|2   151
			──────  ───
			Mewtwo  150

			"""
		let got = Self.render(.minimal)
		#expect(got == expected)
	}

	@Test
	func `markdown draws a delimiter row, escapes pipes, and drops rules`() {
		let expected = """
			| Name   | No. |
			| ------ | --: |
			| Mew\\|2 | 151 |
			| Mewtwo | 150 |

			"""
		let got = Self.render(.markdown)
		#expect(got == expected)
	}

	@Test
	func `markdown always treats the first row as the header`() {
		let table = Table(lines: [.row(["Name"])], style: .markdown)
		let expected = """
			| Name |
			| ---- |

			"""
		let got = table.render()
		#expect(got == expected)
	}
}

struct `Tab-separated input` {
	@Test
	func `splits lines into rows and tabs into cells`() {
		let expected: [Table.Line] = [.row(["Eevee", "133"]), .row(["Snorlax", "", "143"])]
		let got = Table.lines(fromTabSeparated: "Eevee\t133\nSnorlax\t\t143\n")
		#expect(got == expected)
	}

	@Test
	func `reads an empty line as a rule`() {
		let expected: [Table.Line] = [.row(["Vulpix"]), .rule, .row(["Ninetales"])]
		let got = Table.lines(fromTabSeparated: "Vulpix\n\nNinetales\n")
		#expect(got == expected)
	}

	@Test
	func `drops carriage returns and the final newline`() {
		let expected: [Table.Line] = [.row(["Togepi", "175"]), .row(["Togetic", "176"])]
		let got = Table.lines(fromTabSeparated: "Togepi\t175\r\nTogetic\t176\r\n")
		#expect(got == expected)
	}

	@Test
	func `reads empty input as no lines`() {
		#expect(Table.lines(fromTabSeparated: "").isEmpty)
	}
}

struct `Skill instructions` {
	@Test
	func `show the table their example draws`() {
		let table = Table(
			lines: Table.lines(fromTabSeparated: "Name\tCount\nREADME.md\t12\nSources/main.swift\t3\n"),
			alignments: [.left, .right],
			hasHeader: true,
		)
		#expect(TableCommand.skillInstructions.contains(table.render()))
	}
}

struct `Alignment list` {
	@Test
	func `reads comma-separated alignments`() throws {
		let expected: [Table.Alignment] = [.left, .right, .right]
		let got = try TableCommand.alignments(from: "left, right,right")
		#expect(got == expected)
	}

	@Test
	func `rejects an unknown alignment`() {
		#expect(throws: (any Error).self) {
			try TableCommand.alignments(from: "left,center")
		}
	}
}
