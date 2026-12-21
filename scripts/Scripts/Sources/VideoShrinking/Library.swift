import CommandKit
import Foundation

/// The media library that `rip` files rips into and `shrink` finds videos in, with Jellyfin's layout.
public struct Library: Hashable, Sendable {
	/// The library's folder, which holds `Movies`, `TV Shows`, and `Inbox`.
	public var root: URL

	/// The folder that holds a folder for each movie.
	public var moviesFolder: URL {
		root.appending(path: "Movies", directoryHint: .isDirectory)
	}

	/// The folder that holds a folder for each TV show, with a folder for each season inside it.
	public var tvShowsFolder: URL {
		root.appending(path: "TV Shows", directoryHint: .isDirectory)
	}

	/// The folder that holds rips and compressed copies until they're filed. It's on the same volume as the rest of
	/// the library, so filing one is a rename.
	public var inbox: URL {
		root.appending(path: "Inbox", directoryHint: .isDirectory)
	}

	/// Creates the library in the folder `root`.
	public init(root: URL) {
		self.root = root
	}

	/// The video of the movie `name`, written as `Title (Year)`, which has the same name as the movie's folder.
	/// Throws when the library doesn't have it.
	public func movieFile(named name: String) throws -> URL {
		let folder = moviesFolder.appending(path: name, directoryHint: .isDirectory)
		let files = Self.videoExtensions.map { folder.appending(path: "\(name).\($0)", directoryHint: .notDirectory) }
		guard
			!name.contains("/"),
			let file = files.first(where: { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) })
		else {
			throw RuntimeError(
				"""
				There's no movie named \(name) in \(moviesFolder.path(percentEncoded: false)). \
				Movies are named by title and year, like "Trolls (2016)".
				"""
			)
		}

		return file
	}

	/// The videos of season `season` of `show`, in order, without their compressed copies. Only the episodes numbered
	/// in `episodes` are included, or every episode when it's empty. Throws when the library is missing the show, or
	/// one of `episodes`, or has no episodes of the season.
	public func episodeFiles(of show: String, season: Int, episodes: Set<Int>) throws -> [URL] {
		let folder = tvShowsFolder.appending(path: show, directoryHint: .isDirectory)
		guard
			!show.isEmpty,
			!show.contains("/"),
			let paths = FileManager.default.enumerator(atPath: folder.path(percentEncoded: false))
		else {
			throw RuntimeError("There's no show named \(show) in \(tvShowsFolder.path(percentEncoded: false)).")
		}

		var files: [(episode: Int, file: URL)] = []
		for case let path as String in paths {
			let file = folder.appending(path: path, directoryHint: .notDirectory)
			let name = file.deletingPathExtension().lastPathComponent
			guard
				Self.videoExtensions.contains(file.pathExtension.lowercased()),
				!name.hasSuffix(Self.compressedSuffix),
				let match = name.firstMatch(of: #/[Ss](?<season>\d+)[Ee](?<episode>\d+)/#),
				Int(match.season) == season,
				let episode = Int(match.episode),
				episodes.isEmpty || episodes.contains(episode)
			else {
				continue
			}

			files.append((episode, file))
		}

		let missing = episodes.subtracting(files.map(\.episode)).sorted()
		guard missing.isEmpty else {
			let list = missing.map(String.init(_:)).formatted(.list(type: .and))
			throw RuntimeError("Season \(season) of \(show) has no episode \(list).")
		}
		guard !files.isEmpty else {
			throw RuntimeError("The library has no episodes of season \(season) of \(show).")
		}

		return files
			.sorted { ($0.episode, $0.file.lastPathComponent) < ($1.episode, $1.file.lastPathComponent) }
			.map(\.file)
	}
}

// MARK: - Static Members

extension Library {
	/// The library on Gyarados, the drive attached to lucario.
	public static let gyaradosRoot = "/Volumes/Gyarados/Plex"

	/// What the name of a compressed copy ends in, before its extension. Jellyfin shows the part after the dash as
	/// the version's name.
	static let compressedSuffix = " - Compressed"

	/// The extensions of the videos `shrink` reads, in the order it looks for them.
	private static let videoExtensions = ["mkv", "mp4", "m4v"]
}
