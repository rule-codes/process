extension Swift.Clock where Duration == Swift.Duration {
    package func pause(for duration: Swift.Duration) async -> Swift.Bool {
        var left = Swift.max(duration, .zero)
        repeat {
            let step = Swift.min(left, .seconds(Swift.Int32.max))
            do { try await sleep(for: step) } catch { return false }
            left -= step
        } while left > .zero
        return true
    }
}
