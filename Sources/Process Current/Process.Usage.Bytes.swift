public import Process

extension Process.Usage {
    @frozen public struct Bytes: Sendable, Hashable {
        public var read: Cardinal
        public var written: Cardinal

        public init(read: Cardinal, written: Cardinal) {
            self.read = read
            self.written = written
        }
    }
}

extension Process.Usage.Bytes {
    public func since(_ earlier: Self) -> Self {
        Self(
            read: read.subtract.saturating(earlier.read),
            written: written.subtract.saturating(earlier.written)
        )
    }
}
