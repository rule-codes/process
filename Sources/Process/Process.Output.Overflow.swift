extension Process.Output {

    public struct Overflow: OptionSet, Sendable, Hashable {

        public let rawValue: Swift.UInt8

        public init(rawValue: Swift.UInt8) {
            self.rawValue = rawValue
        }
    }
}

extension Process.Output.Overflow {

    public static let stdout = Self(rawValue: 1)

    public static let stderr = Self(rawValue: 2)
}
