import CommandKit
import Foundation
import System

/// A throwaway vault in the temp folder, deleted when the fixture goes away.
final class TemporaryVault {
	let root: URL

	init() throws {
		self.root = FileManager.default
			.temporaryDirectory
			.appending(path: "github-draft-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
			.resolvingSymlinksInPath()
		try FileManager.default.createDirectory(
			at: root.appending(path: ".obsidian"),
			withIntermediateDirectories: true,
		)
	}

	deinit {
		// Ignoring the error here leaves the vault in the temp folder, which doesn't change any result.
		try? FileManager.default.removeItem(at: root)
	}

	/// Writes a file at `path` from the vault root, creating its folders. A file's contents default to
	/// its path, so copies can be told apart.
	@discardableResult
	func write(_ path: String, _ contents: String? = nil) throws -> URL {
		let url = root.appending(path: path)
		try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
		try (contents ?? path).write(to: url, atomically: true, encoding: .utf8)
		return url
	}

	func read(_ url: URL) throws -> String {
		try String(contentsOf: url, encoding: .utf8)
	}
}

extension URL {
	/// The path without a trailing slash or the `/private` that `pwd -P` puts in front of temp
	/// folders. It works on folders that no longer exist, which `resolvingSymlinksInPath()` leaves
	/// alone.
	var normalizedPath: String {
		var path = standardizedFileURL.path(percentEncoded: false)
		if path.hasPrefix("/private/") {
			path.removeFirst("/private".count)
		}
		return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
	}
}

/// A stand-in for `gh` that records each call and acts on the bodies in its folder.
///
/// With `pullRequestScript`, `gh pr create` and `gh pr edit` copy the `--body-file` to the folder's
/// `pr-body`, replace each attached file's staged path with an upload URL, and print a pull request
/// URL for `create`. Listing a staged path in `fail-create` or `fail-edit` makes that upload fail,
/// and a `no-pr` file makes `create` fail outright. `gh pr view` prints `pr-body`.
///
/// With `issueScript`, `gh issue create` numbers each issue from 1 and copies its `--body-file` to
/// `issue-<number>`, and `gh issue edit` copies it over the issue's file. Both save the `--title` as
/// `title-<number>` and upload attachments the same way. `gh issue view` prints the title file for
/// `.title` and the body file otherwise, and fails when the issue has none. A title listed in
/// `fail-open` makes `create` fail for that issue, and a `fail-update` file makes `gh issue edit`
/// fail without changing anything. `gh label list` prints the `labels` file, and fails without one.
struct FakeGitHubCLI {
	static let url = "https://github.com/gmedori/example/pull/7"
	static let issuesURL = "https://github.com/gmedori/example/issues/"
	static let pullRequestScript = """
		#!/bin/sh
		dir="$(dirname "$0")"
		pwd -P >> "$dir/pwd"
		for arg in "$@"; do printf '%s\\n' "$arg" >> "$dir/args"; done
		printf -- '--\\n' >> "$dir/args"
		command="$1 $2"
		subcommand="$2"
		if [ "$command" = "pr view" ]; then cat "$dir/pr-body"; exit 0; fi
		if [ "$command" = "pr create" ] && [ "$3" = "--help" ]; then echo "      --attach file   Attach an image or video file"; exit 0; fi
		if [ "$command" = "pr create" ] && [ -f "$dir/no-pr" ]; then echo "a pull request for branch already exists" >&2; exit 1; fi
		body=""
		attach=""
		while [ $# -gt 0 ]; do
			case "$1" in
				--body-file) body="$2"; shift ;;
				--attach) attach="$attach ${2%%#*}"; shift ;;
			esac
			shift
		done
		cp "$body" "$dir/pr-body"
		status=0
		for file in $attach; do
			if grep -qxF "$file" "$dir/fail-$subcommand" 2>/dev/null; then status=1; continue; fi
			sed -i '' "s|($file)|(https://github.com/user-attachments/assets/${file#./})|g" "$dir/pr-body"
		done
		if [ "$command" = "pr create" ]; then echo "\(FakeGitHubCLI.url)"; fi
		exit $status
		"""

	static let issueScript = """
		#!/bin/sh
		dir="$(dirname "$0")"
		pwd -P >> "$dir/pwd"
		for arg in "$@"; do printf '%s\\n' "$arg" >> "$dir/args"; done
		printf -- '--\\n' >> "$dir/args"
		command="$1 $2"
		subcommand="$2"
		target="$3"
		if [ "$command" = "issue create" ] && [ "$3" = "--help" ]; then echo "  --attach file"; exit 0; fi
		if [ "$command" = "label list" ]; then
			if [ -f "$dir/labels" ]; then cat "$dir/labels"; exit 0; fi
			echo "HTTP 404: Not Found" >&2; exit 1
		fi
		if [ "$command" = "issue view" ]; then
			case "$*" in
				*.title*) cat "$dir/title-${target##*/}" && echo ;;
				*) cat "$dir/issue-${target##*/}" ;;
			esac
			exit
		fi
		if [ "$command" = "issue edit" ] && [ -f "$dir/fail-update" ]; then echo "HTTP 403: Forbidden" >&2; exit 1; fi
		body=""
		attach=""
		title=""
		while [ $# -gt 0 ]; do
			case "$1" in
				--body-file) body="$2"; shift ;;
				--attach) attach="$attach ${2%%#*}"; shift ;;
				--title) title="$2"; shift ;;
			esac
			shift
		done
		if [ "$command" = "issue create" ]; then
			if [ -f "$dir/fail-open" ] && grep -qxF "$title" "$dir/fail-open"; then echo "could not create issue" >&2; exit 1; fi
			number=$(( $(cat "$dir/next" 2>/dev/null || echo 0) + 1 ))
			echo "$number" > "$dir/next"
		else
			number="${target##*/}"
		fi
		cp "$body" "$dir/issue-$number"
		if [ -n "$title" ]; then printf '%s' "$title" > "$dir/title-$number"; fi
		status=0
		for file in $attach; do
			if grep -qxF "$file" "$dir/fail-$subcommand" 2>/dev/null; then status=1; continue; fi
			sed -i '' "s|($file)|(https://github.com/user-attachments/assets/${file#./})|g" "$dir/issue-$number"
		done
		if [ "$command" = "issue create" ]; then echo "\(FakeGitHubCLI.issuesURL)$number"; fi
		exit $status
		"""

	let directory: URL

	var cli: GitHubCLI {
		GitHubCLI(executable: .path(FilePath(directory.appending(path: "gh").path(percentEncoded: false))))
	}

	init(script: String = pullRequestScript) throws {
		self.directory = FileManager.default
			.temporaryDirectory
			.appending(path: "github-draft-fake-gh-\(UUID().uuidString)", directoryHint: .isDirectory)
			.resolvingSymlinksInPath()
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let file = directory.appending(path: "gh")
		try script.write(to: file, atomically: true, encoding: .utf8)
		try FileManager.default.setAttributes(
			[.posixPermissions: 0o755],
			ofItemAtPath: file.path(percentEncoded: false),
		)
	}

	/// Makes the staged paths fail to upload in `gh pr create` or `gh pr edit`.
	func fail(_ staged: [String], in subcommand: String) throws {
		try staged.joined(separator: "\n")
			.appending("\n")
			.write(to: directory.appending(path: "fail-\(subcommand)"), atomically: true, encoding: .utf8)
	}

	func failToOpen() throws {
		try "".write(to: directory.appending(path: "no-pr"), atomically: true, encoding: .utf8)
	}

	/// Makes `gh issue create` fail for the issues with these titles, or for none when it's empty.
	func failToOpen(titles: [String]) throws {
		let file = directory.appending(path: "fail-open")
		if titles.isEmpty {
			try FileManager.default.removeItem(at: file)
		} else {
			try (titles.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
		}
	}

	/// Gives the repo these labels for `gh label list`.
	func setLabels(_ labels: [String]) throws {
		try (labels.joined(separator: "\n") + "\n")
			.write(to: directory.appending(path: "labels"), atomically: true, encoding: .utf8)
	}

	/// Puts an issue with this number, title, and body on the stand-in's GitHub.
	func setIssue(_ number: Int, title: String, body: String) throws {
		try title.write(to: directory.appending(path: "title-\(number)"), atomically: true, encoding: .utf8)
		try body.write(to: directory.appending(path: "issue-\(number)"), atomically: true, encoding: .utf8)
	}

	/// Makes `gh issue edit` fail without changing the issue.
	func failToUpdate() throws {
		try "".write(to: directory.appending(path: "fail-update"), atomically: true, encoding: .utf8)
	}

	/// The title of the issue with this number, as the stand-in last saved it.
	func issueTitle(_ number: Int) throws -> String {
		try String(contentsOf: directory.appending(path: "title-\(number)"), encoding: .utf8)
	}

	/// The body of the issue with this number, as the stand-in last saved it.
	func issueBody(_ number: Int) throws -> String {
		try String(contentsOf: directory.appending(path: "issue-\(number)"), encoding: .utf8)
	}

	/// The arguments of each call, in order, or none when `gh` was never run.
	func calls() throws -> [[String]] {
		guard FileManager.default.fileExists(atPath: directory.appending(path: "args").path(percentEncoded: false))
		else {
			return []
		}

		let text = try String(contentsOf: directory.appending(path: "args"), encoding: .utf8)
		var calls: [[String]] = []
		var current: [String] = []
		for line in text.split(separator: "\n", omittingEmptySubsequences: false).dropLast() {
			if line == "--" {
				calls.append(current)
				current = []
			} else {
				current.append(String(line))
			}
		}
		return calls
	}

	/// The folder each call ran in, in order.
	func workingDirectories() throws -> [String] {
		try String(contentsOf: directory.appending(path: "pwd"), encoding: .utf8)
			.split(separator: "\n")
			.map(String.init)
	}

	func pullRequestBody() throws -> String {
		try String(contentsOf: directory.appending(path: "pr-body"), encoding: .utf8)
	}
}
