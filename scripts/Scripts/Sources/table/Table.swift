/// Rows of text laid out in columns and drawn with box-drawing characters, with optional rules between rows.
struct Table {
	/// The table's rows and the rules between them, from top to bottom.
	var lines: [Line]
	/// How each column lines up its cells, by position. Columns past the end of the list line up on the left.
	var alignments: [Alignment] = []
	/// Whether the first row holds column names, which get a rule under them. A Markdown table always has one.
	var hasHeader = false
	/// The characters the table is drawn with.
	var style: Style = .rounded

	/// Draws the table, one line per row and border, ending in a newline. A table with no cells draws nothing.
	///
	/// A rule is drawn only between two rows. Rules before the first row or after the last are dropped, and
	/// rules in a row with nothing between them draw once, so the table never has two borders in a row. A
	/// Markdown table draws no rules, since Markdown has no way to show them.
	func render() -> String {
		let rows = lines.compactMap { line in
			switch line {
				case let .row(cells): cells.map(style.escaped)
				case .rule: nil
			}
		}
		let columnCount = rows.map(\.count).max() ?? 0
		guard columnCount > 0 else { return "" }

		// A Markdown column is at least as wide as the dashes its delimiter row needs.
		let minimumWidth = style == .markdown ? Self.minimumDelimiterLength : 0
		let widths = (0 ..< columnCount).map { column in
			max(rows.map { column < $0.count ? $0[column].count : 0 }.max() ?? 0, minimumWidth)
		}
		let frame = style.frame
		let hasHeader = hasHeader || style == .markdown
		// Markdown needs its delimiter row even under a lone header, and a border style skips a rule with no rows
		// under it.
		let drawsHeaderRule = hasHeader && (rows.count > 1 || style == .markdown)

		var output = [frame.top?.line(widths: widths, padding: frame.padding)]
		var rowIndex = 0
		var pendingRule: Rule? = nil
		for line in lines {
			switch line {
				case .row:
					if let pendingRule {
						output.append(pendingRule.line(widths: widths, padding: frame.padding))
					}
					pendingRule = nil
					output.append(frame.line(for: rows[rowIndex], widths: widths, alignments: alignments))
					if drawsHeaderRule, rowIndex == 0 {
						output.append(headerRule(frame: frame, widths: widths))
					}
					rowIndex += 1
				case .rule:
					pendingRule = rowIndex > 0 && !(hasHeader && rowIndex == 1) ? frame.rule : nil
			}
		}
		output.append(frame.bottom?.line(widths: widths, padding: frame.padding))
		return output.compactMap(\.self).joined(separator: "\n") + "\n"
	}
}

// MARK: - Supporting Types

extension Table {
	/// One line of a table's input, either a row of cells or a rule between rows.
	enum Line: Equatable {
		/// A row of cells. A row with fewer cells than the widest row gets empty cells at its end.
		case row([String])
		/// A rule across the table between the rows around it.
		case rule
	}

	/// Which side of its column a cell's text lines up with.
	enum Alignment: String, CaseIterable {
		case left
		case right
	}

	/// The characters a table is drawn with.
	enum Style: String, CaseIterable {
		/// Light lines with square corners.
		case square
		/// Light lines with rounded corners.
		case rounded
		/// Heavy lines.
		case heavy
		/// Double lines.
		case double
		/// A heavy outer border and header rule, with light lines inside.
		case mixed
		/// No border, with two spaces between columns and light rules.
		case minimal
		/// A Markdown table, which renders as a table in a note.
		case markdown
	}

	/// A horizontal line across the table, like a border or a rule between rows.
	fileprivate struct Rule {
		/// The character at the start of the line.
		var left: String
		/// The character that runs across each column.
		var fill: String
		/// The character where the line crosses the line between two columns.
		var junction: String
		/// The character at the end of the line.
		var right: String

		/// The line across columns that are `widths` characters wide, each with `padding` more characters of fill
		/// for the spaces around its text.
		func line(widths: [Int], padding: Int) -> String {
			let segments = widths.map { String(repeating: fill, count: $0 + padding) }
			return left + segments.joined(separator: junction) + right
		}
	}

	/// Everything a style draws, from the borders to what sits between two cells.
	fileprivate struct Frame {
		/// The border above the first row, when the style draws one.
		var top: Rule? = nil
		/// The rule under the header row. A Markdown table draws its delimiter row instead.
		var headerRule: Rule? = nil
		/// The rule an empty input line draws between rows, when the style draws one.
		var rule: Rule? = nil
		/// The border below the last row, when the style draws one.
		var bottom: Rule? = nil
		/// What each row starts with, before its first cell.
		var rowStart: String
		/// What goes between two cells of a row.
		var cellSeparator: String
		/// What each row ends with, after its last cell.
		var rowEnd: String
		/// The fill a rule adds to each column for the spaces around a cell's text.
		var padding: Int

		/// The row as a line, with each cell padded to its column's width and lined up by `alignments`.
		func line(for cells: [String], widths: [Int], alignments: [Alignment]) -> String {
			let padded = widths.indices.map { column in
				let cell = column < cells.count ? cells[column] : ""
				return Table.pad(cell, to: widths[column], alignment: Table.alignment(of: column, in: alignments))
			}
			let line = rowStart + padded.joined(separator: cellSeparator) + rowEnd
			return String(line.reversed().drop { $0 == " " }.reversed())
		}
	}
}

// MARK: - Static Members

extension Table {
	/// The spaces around each cell's text in a bordered style, one on each side, which its rules cover too.
	fileprivate static let cellPadding = 2

	/// The fewest dashes Markdown allows in a column of a table's delimiter row.
	fileprivate static let minimumDelimiterLength = 3

	/// Reads tab-separated text, where each line is a row and tabs separate its cells. An empty line is a rule. The
	/// newline that ends the last line doesn't start another line.
	static func lines(fromTabSeparated text: String) -> [Line] {
		// Swift reads `\r\n` as one character, which `isNewline` matches along with `\n`.
		var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
		if lines.last?.isEmpty == true {
			lines.removeLast()
		}

		return lines.map { line in
			line.isEmpty ? .rule : .row(line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init))
		}
	}

	fileprivate static func alignment(of column: Int, in alignments: [Alignment]) -> Alignment {
		column < alignments.count ? alignments[column] : .left
	}

	fileprivate static func pad(_ cell: String, to width: Int, alignment: Alignment) -> String {
		let padding = String(repeating: " ", count: max(0, width - cell.count))
		return switch alignment {
			case .left: cell + padding
			case .right: padding + cell
		}
	}
}

// MARK: - Private Helpers

extension Table {
	private func headerRule(frame: Frame, widths: [Int]) -> String {
		guard style == .markdown else {
			return frame.headerRule?.line(widths: widths, padding: frame.padding) ?? ""
		}

		// Markdown's delimiter row is a row of dashes, where a colon at the end lines a column up on the right.
		let cells = widths.indices.map { column in
			switch Self.alignment(of: column, in: alignments) {
				case .left: String(repeating: "-", count: widths[column])
				case .right: String(repeating: "-", count: widths[column] - 1) + ":"
			}
		}
		return frame.line(for: cells, widths: widths, alignments: [])
	}
}

extension Table.Style {
	fileprivate var frame: Table.Frame {
		switch self {
			case .square:
				.bordered(
					top: Table.Rule(left: "┌", fill: "─", junction: "┬", right: "┐"),
					rule: Table.Rule(left: "├", fill: "─", junction: "┼", right: "┤"),
					bottom: Table.Rule(left: "└", fill: "─", junction: "┴", right: "┘"),
					vertical: "│",
				)
			case .rounded:
				.bordered(
					top: Table.Rule(left: "╭", fill: "─", junction: "┬", right: "╮"),
					rule: Table.Rule(left: "├", fill: "─", junction: "┼", right: "┤"),
					bottom: Table.Rule(left: "╰", fill: "─", junction: "┴", right: "╯"),
					vertical: "│",
				)
			case .heavy:
				.bordered(
					top: Table.Rule(left: "┏", fill: "━", junction: "┳", right: "┓"),
					rule: Table.Rule(left: "┣", fill: "━", junction: "╋", right: "┫"),
					bottom: Table.Rule(left: "┗", fill: "━", junction: "┻", right: "┛"),
					vertical: "┃",
				)
			case .double:
				.bordered(
					top: Table.Rule(left: "╔", fill: "═", junction: "╦", right: "╗"),
					rule: Table.Rule(left: "╠", fill: "═", junction: "╬", right: "╣"),
					bottom: Table.Rule(left: "╚", fill: "═", junction: "╩", right: "╝"),
					vertical: "║",
				)
			case .mixed:
				Table.Frame(
					top: Table.Rule(left: "┏", fill: "━", junction: "┯", right: "┓"),
					headerRule: Table.Rule(left: "┣", fill: "━", junction: "┿", right: "┫"),
					rule: Table.Rule(left: "┠", fill: "─", junction: "┼", right: "┨"),
					bottom: Table.Rule(left: "┗", fill: "━", junction: "┷", right: "┛"),
					rowStart: "┃ ",
					cellSeparator: " │ ",
					rowEnd: " ┃",
					padding: Table.cellPadding,
				)
			case .minimal:
				Table.Frame(
					top: nil,
					headerRule: Table.Rule(left: "", fill: "─", junction: "  ", right: ""),
					rule: Table.Rule(left: "", fill: "─", junction: "  ", right: ""),
					bottom: nil,
					rowStart: "",
					cellSeparator: "  ",
					rowEnd: "",
					padding: 0,
				)
			case .markdown:
				Table.Frame(
					top: nil,
					headerRule: nil,
					rule: nil,
					bottom: nil,
					rowStart: "| ",
					cellSeparator: " | ",
					rowEnd: " |",
					padding: 0,
				)
		}
	}

	/// The cell's text as the style shows it. Markdown escapes `|`, which would otherwise end the cell.
	fileprivate func escaped(_ cell: String) -> String {
		self == .markdown ? cell.replacing("|", with: #"\|"#) : cell
	}
}

extension Table.Frame {
	/// A frame with a full border of one weight, where the header rule and the rules between rows match, and
	/// `vertical` runs down both edges and between columns.
	fileprivate static func bordered(top: Table.Rule, rule: Table.Rule, bottom: Table.Rule, vertical: String) -> Self {
		Self(
			top: top,
			headerRule: rule,
			rule: rule,
			bottom: bottom,
			rowStart: vertical + " ",
			cellSeparator: " " + vertical + " ",
			rowEnd: " " + vertical,
			padding: Table.cellPadding,
		)
	}
}
