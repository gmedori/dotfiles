import CommandKit
import Darwin

extension MakeMKV {
	/// Reads the disc with `discInfo()`, showing a loading animation until MakeMKV finishes, then the disc's name.
	func readDiscShowingProgress() async throws -> Disc {
		let loading = Terminal.echoLoadingText(writesNewlineOnCancellation: false) { symbol in
			"💿 Reading the disc \(symbol)"
		}
		let disc: Result<Disc, any Error>
		do {
			disc = try await .success(discInfo())
		} catch {
			disc = .failure(error)
		}
		loading.cancel()
		await loading.value
		Terminal.clearLine()
		if case let .success(disc) = disc {
			print("💿 \(disc.name, foreground: .cyan)")
		}
		// Standard output is buffered when it isn't a terminal. Flushing it here keeps an error, which goes to
		// standard error, from landing before the lines above.
		fflush(stdout)
		return try disc.get()
	}
}
