/// What `create` did with a batch of issues, printed as JSON.
struct CreatedIssues: Codable, Equatable, Sendable {
	/// Each issue in the batch, in filing order.
	var issues: [CreatedIssue]
	/// Whether every draft in the batch now holds GitHub's copy of its issue's body. It's `false`
	/// when an issue didn't open, an upload or a link is still missing, or a body couldn't be read.
	var bodiesReplaced: Bool
	/// The full paths of the attachments that no note embeds anymore, once every body is replaced.
	var trash: [String]
	/// The full paths of the attachments that another note still embeds.
	var kept: [String]
}

/// What `create` did with one issue in a batch.
struct CreatedIssue: Codable, Equatable, Sendable {
	/// The draft's path from the vault root.
	var draft: String
	/// The issue's title.
	var title: String? = nil
	/// The issue's URL, or `nil` when it wasn't filed.
	var url: String? = nil
	/// The issue as the vault links it, like `core#1234`.
	var issue: String? = nil
	/// Whether the draft was already filed when `create` started, so it wasn't filed again.
	var alreadyFiled: Bool
	/// How many attachments uploaded.
	var uploaded: Int
	/// The vault paths of the attachments that didn't upload.
	var failed: [String]
	/// What went wrong, like what `gh` printed when it didn't file the issue.
	var error: String? = nil
}
