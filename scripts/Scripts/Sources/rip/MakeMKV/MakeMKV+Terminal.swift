import CommandKit
import Darwin

extension MakeMKV {
	/// Reads the disc with `discInfo()`, showing a loading animation until MakeMKV finishes.
	func readDiscShowingProgress() async throws -> Disc {
		let loading = Terminal.echoLoadingText(prefix: "Reading the disc ")
		let disc: Result<Disc, any Error>
		do {
			disc = try await .success(discInfo())
		} catch {
			disc = .failure(error)
		}
		loading.cancel()
		await loading.value
		// The loading animation ends its line on standard output, which is buffered when it isn't a terminal.
		// Flushing it here keeps an error, which goes to standard error, from landing on the animation's line.
		fflush(stdout)
		return try disc.get()
	}
}
