import Foundation

/// The media library that `rip` files rips into, with Jellyfin's layout.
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

	/// The folder that holds rips until they're filed. It's on the same volume as the rest of the library, so
	/// filing a rip is a rename.
	public var inbox: URL {
		root.appending(path: "Inbox", directoryHint: .isDirectory)
	}

	/// Creates the library in the folder `root`.
	public init(root: URL) {
		self.root = root
	}
}

// MARK: - Static Members

extension Library {
	/// The library on Gyarados, the drive attached to lucario.
	public static let gyaradosRoot = "/Volumes/Gyarados/Plex"
}
