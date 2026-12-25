public import Process

extension Process.Usage {
    @frozen public struct Switches: Sendable, Hashable {
        public var voluntary: Cardinal
        public var involuntary: Cardinal

        public init(voluntary: Cardinal, involuntary: Cardinal) {
            self.voluntary = voluntary
            self.involuntary = involuntary
        }
    }
}

extension Process.Usage.Switches {
    public func since(_ earlier: Self) -> Self {
        Self(
            voluntary: voluntary.subtract.saturating(earlier.voluntary),
            involuntary: involuntary.subtract.saturating(earlier.involuntary)
        )
    }
}
