import CommandKit

extension GitHubCLI {
	/// Whether this `gh` can upload files with `--attach` when it creates `noun`, which is `pr` or
	/// `issue`. It's `false` when `gh` can't be run.
	func supportsAttach(creating noun: String = "pr") async -> Bool {
		// Ignoring the error here means a `gh` that can't be run reads as one that can't attach files,
		// which stops the skill before it files anything.
		guard let output = try? await run([noun, "create", "--help"]) else {
			return false
		}

		return (output.standardOutput + output.standardError).contains("--attach")
	}

	/// The body of the pull request at `url`.
	func pullRequestBody(_ url: String) async throws -> String {
		try await output(["pr", "view", url, "--json", "body", "-q", ".body"])
	}
}
