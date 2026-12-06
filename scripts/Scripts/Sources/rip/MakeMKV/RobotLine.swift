/// One line of what `makemkvcon` prints with `-r`, like `TINFO:0,9,0,"1:59:48"`.
struct RobotLine: Hashable, Sendable {
	/// What the line reports, like `TINFO` for a title's attribute or `MSG` for a message.
	var kind: String

	/// The comma-separated values after the kind, with the quotes and escapes taken out of strings.
	var fields: [String]

	/// Reads `line`, or returns `nil` when it has no kind before a colon.
	init?(_ line: some StringProtocol) {
		guard let colon = line.firstIndex(of: ":") else { return nil }

		self.kind = String(line[..<colon])
		self.fields = Self.fields(in: line[line.index(after: colon)...])
	}
}

// MARK: - Private Helpers

extension RobotLine {
	/// Splits `text` at the commas outside quotes. MakeMKV quotes every string and escapes quotes and control
	/// characters inside one with a backslash, so a backslash keeps the character after it.
	private static func fields(in text: some StringProtocol) -> [String] {
		var fields: [String] = []
		var field = ""
		var isQuoted = false
		var isEscaped = false
		for character in text {
			if isEscaped {
				field.append(character)
				isEscaped = false
			} else if character == "\\", isQuoted {
				isEscaped = true
			} else if character == "\"" {
				isQuoted.toggle()
			} else if character == ",", !isQuoted {
				fields.append(field)
				field = ""
			} else {
				field.append(character)
			}
		}
		fields.append(field)
		return fields
	}
}
