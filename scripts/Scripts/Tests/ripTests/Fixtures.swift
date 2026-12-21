import CommandKit
import Foundation
import System
import Testing
import VideoShrinking
@testable import rip

/// A `makemkvcon` that records its arguments. For `info`, it prints set output and exits with a set status. For
/// `mkv`, it reports the progress of two operations and makes an empty file with the name that output gives the title.
/// Beside it are a `pgrep` that finds MakeMKV's app only once `openApp()` is called, a `drutil` whose `status`
/// lists a disc at `/dev/disk6` until `emptyDrive()` is called, and a `diskutil`. The `drutil` and `diskutil` record
/// their arguments.
struct StandInMakeMKV {
	/// The folder that holds the script, its output, and the arguments it was given.
	let directory: URL

	/// A `MakeMKV` that runs this stand-in.
	var makeMKV: MakeMKV {
		MakeMKV(
			executable: .path(FilePath(directory.appending(path: "makemkvcon").path(percentEncoded: false))),
			pgrep: .path(FilePath(directory.appending(path: "pgrep").path(percentEncoded: false))),
			drutil: .path(FilePath(directory.appending(path: "drutil").path(percentEncoded: false))),
			diskutil: .path(FilePath(directory.appending(path: "diskutil").path(percentEncoded: false))),
		)
	}

	init(output: String, status: Int = 0) throws {
		self.directory = FileManager.default
			.temporaryDirectory
			.appending(path: "rip-stand-in-makemkvcon-\(UUID().uuidString)", directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		try output.write(to: directory.appending(path: "output"), atomically: true, encoding: .utf8)
		let script = directory.appending(path: "makemkvcon")
		try """
			#!/bin/sh
			dir="$(dirname "$0")"
			echo "$@" >> "$dir/calls"
			for argument; do
				case "$argument" in
					info) command=info ;;
					mkv) command=mkv ;;
				esac
			done
			if [ "$command" = info ]; then
				cat "$dir/output"
				exit \(status)
			fi
			eval folder=\\${$#}
			eval title=\\${$(($# - 1))}
			if [ -e "$dir/fail-mkv" ]; then
				# `fail-mkv` holds how many more runs fail, or nothing when every run fails.
				remaining="$(cat "$dir/fail-mkv")"
				if [ -z "$remaining" ] || [ "$remaining" -gt 0 ]; then
					if [ -n "$remaining" ]; then
						echo $((remaining - 1)) > "$dir/fail-mkv"
					fi
					echo 'MSG:5003,0,0,"Failed to save title \\"Endor\\"","Failed"'
					exit 1
				fi
			fi
			echo 'PRGV:0,0,65536'
			echo 'PRGT:3400,0,"Opening Blu-ray disc"'
			echo 'PRGV:0,32768,65536'
			echo 'PRGT:5018,0,"Saving to MKV file"'
			echo 'PRGV:0,0,65536'
			echo 'PRGV:0,65536,65536'
			name="$(grep "^TINFO:$title,27," "$dir/output" | cut -d '"' -f 2)"
			touch "$folder/$name"
			echo 'MSG:5036,0,1,"Copy complete. 1 titles saved.","Copy complete. %1 titles saved.","1"'
			"""
		.write(to: script, atomically: true, encoding: .utf8)
		try """
			#!/bin/sh
			[ -e "$(dirname "$0")/app-open" ]
			"""
		.write(to: directory.appending(path: "pgrep"), atomically: true, encoding: .utf8)
		try """
			#!/bin/sh
			dir="$(dirname "$0")"
			echo "$@" >> "$dir/drutil-calls"
			if [ "$1" = status ] && [ ! -e "$dir/empty-drive" ]; then
				echo '           Type: DVD-ROM              Name: /dev/disk6'
			fi
			"""
		.write(to: directory.appending(path: "drutil"), atomically: true, encoding: .utf8)
		try """
			#!/bin/sh
			echo "$@" >> "$(dirname "$0")/diskutil-calls"
			"""
		.write(to: directory.appending(path: "diskutil"), atomically: true, encoding: .utf8)
		for name in ["makemkvcon", "pgrep", "drutil", "diskutil"] {
			try FileManager.default.setAttributes(
				[.posixPermissions: 0o755],
				ofItemAtPath: directory.appending(path: name).path(percentEncoded: false),
			)
		}
	}

	/// The arguments the stand-in was last run with, separated by spaces.
	func arguments() throws -> String {
		try calls().last ?? ""
	}

	/// The arguments of every run of the stand-in, in order, each separated by spaces.
	func calls() throws -> [String] {
		let calls = directory.appending(path: "calls")
		guard FileManager.default.fileExists(atPath: calls.path(percentEncoded: false)) else { return [] }

		return try String(contentsOf: calls, encoding: .utf8).split(separator: "\n").map(String.init)
	}

	/// Makes every `mkv` run fail.
	func failToRip() throws {
		try "".write(to: directory.appending(path: "fail-mkv"), atomically: true, encoding: .utf8)
	}

	/// Makes the next `count` runs of `mkv` fail.
	func failToRip(times count: Int) throws {
		try String(count).write(to: directory.appending(path: "fail-mkv"), atomically: true, encoding: .utf8)
	}

	/// Makes the stand-in `pgrep` find MakeMKV's app.
	func openApp() throws {
		try "".write(to: directory.appending(path: "app-open"), atomically: true, encoding: .utf8)
	}

	/// Makes the stand-in `drutil` list no disc in the drive.
	func emptyDrive() throws {
		try "".write(to: directory.appending(path: "empty-drive"), atomically: true, encoding: .utf8)
	}

	/// The arguments of every run of the stand-in `drutil`, in order.
	func drutilCalls() throws -> [String] {
		try toolCalls("drutil-calls")
	}

	/// The arguments of every run of the stand-in `diskutil`, in order.
	func diskutilCalls() throws -> [String] {
		try toolCalls("diskutil-calls")
	}

	/// The lines of the file `name` that a stand-in writes its arguments to, or none when the stand-in hasn't run.
	private func toolCalls(_ name: String) throws -> [String] {
		let calls = directory.appending(path: name)
		guard FileManager.default.fileExists(atPath: calls.path(percentEncoded: false)) else { return [] }

		return try String(contentsOf: calls, encoding: .utf8).split(separator: "\n").map(String.init)
	}
}

/// An `mkvmerge` that records its arguments and splits a file at chapters by making an empty file for each part,
/// numbered the way mkvmerge numbers them. It reports its progress and each file it starts the way mkvmerge does in
/// GUI mode, a warning when it exits with 1, and an error when it exits with anything higher.
struct StandInMKVMerge {
	/// The folder that holds the script and the arguments it was given.
	let directory: URL

	/// The stand-in, to run in place of mkvmerge.
	var executable: Executable {
		.path(FilePath(directory.appending(path: "mkvmerge").path(percentEncoded: false)))
	}

	init(status: Int = 0) throws {
		self.directory = FileManager.default
			.temporaryDirectory
			.appending(path: "rip-stand-in-mkvmerge-\(UUID().uuidString)", directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let script = directory.appending(path: "mkvmerge")
		try """
			#!/bin/sh
			dir="$(dirname "$0")"
			echo "$@" >> "$dir/calls"
			# The arguments are `--gui-mode -o output-%03d.mkv --split chapters:<list> <input>`. mkvmerge makes a
			# file for the chapters before the first one listed, when there are any, and one starting at each
			# chapter listed.
			list="${5#chapters:}"
			count="$(echo "$list" | tr ',' '\\n' | wc -l)"
			if [ "${list%%,*}" -gt 1 ]; then
				count=$((count + 1))
			fi
			number=1
			while [ "$number" -le "$count" ]; do
				if [ "$number" -gt 1 ]; then
					echo "#GUI#splitting_before_timestamp 00:00:0$number.000000000"
				fi
				echo "The file '$(printf 'output-%03d.mkv' "$number")' has been opened for writing."
				touch "$(printf 'output-%03d.mkv' "$number")"
				echo "#GUI#progress $((number * 100 / count))%"
				number=$((number + 1))
			done
			if [ \(status) -eq 1 ]; then
				echo "#GUI#warning Invalid chapter number '9' for '--split'."
			elif [ \(status) -ne 0 ]; then
				echo "#GUI#error The file '$6' could not be opened for reading."
			fi
			exit \(status)
			"""
		.write(to: script, atomically: true, encoding: .utf8)
		try FileManager.default.setAttributes(
			[.posixPermissions: 0o755],
			ofItemAtPath: script.path(percentEncoded: false),
		)
	}

	/// The arguments of every run of the stand-in, in order, each separated by spaces.
	func calls() throws -> [String] {
		let calls = directory.appending(path: "calls")
		guard FileManager.default.fileExists(atPath: calls.path(percentEncoded: false)) else { return [] }

		return try String(contentsOf: calls, encoding: .utf8).split(separator: "\n").map(String.init)
	}
}

/// A library in a temporary folder, with empty `Movies`, `TV Shows`, and `Inbox` folders.
struct TemporaryLibrary {
	/// The library.
	let library: Library

	init() throws {
		let root = FileManager.default
			.temporaryDirectory
			.appending(path: "rip-library-\(UUID().uuidString)", directoryHint: .isDirectory)
		self.library = Library(root: root)
		for folder in [library.moviesFolder, library.tvShowsFolder, library.inbox] {
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		}
	}

	/// The paths of the files and folders in the library, relative to its folder and sorted.
	func contents() throws -> [String] {
		let root = library.root.resolvingSymlinksInPath().path(percentEncoded: false)
		let enumerator = try #require(FileManager.default.enumerator(atPath: root))
		return enumerator.compactMap { $0 as? String }.sorted()
	}
}

/// Real output from `makemkvcon`, kept in the `Fixtures` folder.
enum RecordedOutput {
	/// `makemkvcon -r --minlength=120 info disc:0` for the Blu-ray of Trolls, without its `SINFO` lines and with the
	/// drive's serial number taken out.
	static func trollsBluRayInfo() throws -> String {
		let url = try #require(
			Bundle.module.url(forResource: "trolls-blu-ray-info", withExtension: "txt", subdirectory: "Fixtures")
		)
		return try String(contentsOf: url, encoding: .utf8)
	}

	/// `makemkvcon -r --minlength=120 info disc:0` for the DVD of Pokemon season 20, disc 2, which holds seven
	/// episodes in one title, without its `SINFO` lines and with the drive's serial number taken out.
	static func pokemonDVDInfo() throws -> String {
		let url = try #require(
			Bundle.module.url(forResource: "pokemon-dvd-info", withExtension: "txt", subdirectory: "Fixtures")
		)
		return try String(contentsOf: url, encoding: .utf8)
	}
}
