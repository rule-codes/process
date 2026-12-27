extension Swift.Clock where Duration == Swift.Duration {
    package func pause(for duration: Swift.Duration) async throws(any Swift.Error) {
        var left = Swift.max(duration, .zero)
        repeat {
            let step = Swift.min(left, .seconds(Swift.Int32.max))
            try await sleep(for: step)
            left -= step
        } while left > .zero
    }
}
