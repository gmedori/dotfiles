import CommandKit
import Foundation

extension GitHubCLI {
	/// The body of the issue at `url`.
	func issueBody(_ url: String) async throws -> String {
		try await output(["issue", "view", url, "--json", "body", "-q", ".body"])
	}

	/// The title of the issue at `url`.
	func issueTitle(_ url: String) async throws -> String {
		try await output(["issue", "view", url, "--json", "title", "-q", ".title"])
			.trimmingCharacters(in: .newlines)
	}

	/// The names of up to `limit` labels in `repo`, as `owner/name`.
	func labels(in repo: String, limit: Int) async throws -> [String] {
		try await output(["label", "list", "-R", repo, "--limit", "\(limit)", "--json", "name", "-q", ".[].name"])
			.split(separator: "\n")
			.map(String.init)
	}
}
