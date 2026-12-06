/// A title to rip, and the name of its file in the library.
struct PlannedFile: Hashable, Sendable {
	/// The title on the disc.
	var title: Disc.Title

	/// The name of the title's file in the library.
	var fileName: String
}
