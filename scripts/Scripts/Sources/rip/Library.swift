import Foundation

/// The media library that `rip` files rips into, with Jellyfin's layout.
struct Library: Sendable {
	/// The library's folder, which holds `Movies`, `TV Shows`, and `Inbox`.
	var root: URL

	/// The folder that holds a folder for each movie.
	var moviesFolder: URL {
		root.appending(path: "Movies", directoryHint: .isDirectory)
	}

	/// The folder that holds a folder for each TV show, with a folder for each season inside it.
	var tvShowsFolder: URL {
		root.appending(path: "TV Shows", directoryHint: .isDirectory)
	}

	/// The folder that holds rips until they're filed. It's on the same volume as the rest of the library, so
	/// filing a rip is a rename.
	var inbox: URL {
		root.appending(path: "Inbox", directoryHint: .isDirectory)
	}
}

// MARK: - Static Members

extension Library {
	/// The library on Gyarados, the drive attached to lucario.
	static let gyaradosRoot = "/Volumes/Gyarados/Plex"
}
