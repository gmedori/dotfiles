/// What `update` did with a batch of filed issues, printed as JSON.
struct UpdatedIssues: Codable, Equatable, Sendable {
	/// Each issue in the batch, in the order `prepare` staged them.
	var issues: [UpdatedIssue]
	/// Whether every draft in the batch now holds GitHub's copy of its issue's body. It's `false`
	/// when an issue couldn't be updated or an upload is still missing.
	var bodiesReplaced: Bool
	/// The full paths of the attachments that no note embeds anymore, once every body is replaced.
	var trash: [String]
	/// The full paths of the attachments that another note still embeds.
	var kept: [String]
}

/// What `update` did with one filed issue.
struct UpdatedIssue: Codable, Equatable, Sendable {
	/// The draft's path from the vault root.
	var draft: String
	/// The draft's title, which the issue gets.
	var title: String? = nil
	/// The issue's URL.
	var url: String
	/// The issue as the vault links it, like `core#1234`.
	var issue: String
	/// Whether `update` edited the issue. It's `false` when the draft had nothing to change, or when
	/// the edit didn't happen.
	var updated: Bool
	/// How many attachments uploaded.
	var uploaded: Int
	/// The vault paths of the attachments that didn't upload.
	var failed: [String]
	/// What went wrong, like what `gh` printed when it didn't edit the issue.
	var error: String? = nil
}
