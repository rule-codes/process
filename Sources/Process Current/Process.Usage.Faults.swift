public import Process

extension Process.Usage {
    @frozen public struct Faults: Sendable, Hashable {
        public var minor: Cardinal
        public var major: Cardinal

        public init(minor: Cardinal, major: Cardinal) {
            self.minor = minor
            self.major = major
        }
    }
}

extension Process.Usage.Faults {
    public func since(_ earlier: Self) -> Self {
        Self(
            minor: minor.subtract.saturating(earlier.minor),
            major: major.subtract.saturating(earlier.major)
        )
    }
}
