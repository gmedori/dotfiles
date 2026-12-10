/// What `prepare` found in a batch of issue drafts. `prepare` prints it as JSON and saves it in the
/// staging folder as `issues.json`, which `create` reads.
struct PreparedIssueBatch: Codable, Equatable, Sendable {
	/// Whether `errors` is empty.
	var ok: Bool
	/// Every problem that stops the batch from being filed, as sentences that name their drafts.
	var errors: [String]
	/// Files over GitHub's size limits, drafts already filed, and labels that couldn't be checked,
	/// as sentences.
	var warnings: [String]
	/// The numbers of the images that have no alt text, among the issues still to be filed.
	var needsAlt: [Int]
	/// The paths from the vault root of the drafts that `prepare` added because other drafts in the
	/// batch link to them.
	var added: [String]
	/// The issues in the order `create` files them.
	var issues: [PreparedIssue]
	/// The vault's root folder.
	var vault: String
	/// The staging folder, which holds a folder for each issue and `issues.json`.
	var stageDir: String
	/// Whether the installed `gh` has `--attach`. It's `nil` when there are no attachments, since
	/// it's only checked then, and the JSON leaves it out.
	// swiftlint:disable:next discouraged_optional_boolean
	var ghSupportsAttach: Bool? = nil
}

/// One issue in a batch that `prepare` staged.
struct PreparedIssue: Codable, Equatable, Sendable {
	/// The issue's place in the filing order, counting from 1.
	var number: Int
	/// The draft's path from the vault root.
	var draft: String
	/// The draft's title, which is the issue's title.
	var title: String? = nil
	/// The draft's `repo`, as `owner/name`.
	var repo: String? = nil
	/// The labels the issue gets.
	var labels: [String]
	/// The GitHub logins the issue is assigned to.
	var assignees: [String]
	/// The issue this one is a sub-issue of.
	var parent: IssueTarget? = nil
	/// The issues that block this one.
	var blockedBy: [IssueTarget]
	/// The issue's URL, when the draft was already filed before `prepare` ran.
	var filed: String? = nil
	/// The title of the issue on GitHub, when the draft was already filed.
	var currentTitle: String? = nil
	/// The file in the issue's staging folder that holds the body of the issue on GitHub, when the
	/// draft was already filed.
	var currentBodyFile: String? = nil
	/// Whether the draft's title or staged body differs from the issue's on GitHub, which is what
	/// `update` changes. It's `nil` when the draft wasn't filed, and the JSON leaves it out.
	// swiftlint:disable:next discouraged_optional_boolean
	var changed: Bool? = nil
	/// Every image and video the body embeds, in the order they first appear.
	var attachments: [Attachment]
	/// The label of each `<!-- TODO: … -->` placeholder in the body.
	var placeholders: [String]
	/// The issue's staging folder, which holds its copies and `body.md`.
	var stageDir: String
	/// The staged body, which is the draft's body with each embed pointing at its copy and each
	/// link to an issue draft rewritten.
	var bodyFile: String
}

/// An issue that a draft's `parent` or `blocked by` names, which is either a draft in the batch or
/// an issue already on GitHub. Exactly one of the two is set.
struct IssueTarget: Codable, Equatable, Sendable {
	/// The path from the vault root of a draft in the batch, which is filed first.
	var draft: String? = nil
	/// The URL of an issue on GitHub.
	var issue: String? = nil
}
