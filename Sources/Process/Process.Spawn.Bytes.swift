extension Process.Spawn {

    public struct Bytes: Sendable, Equatable, Hashable {

        public var arguments: [[UInt8]]

        public var environment: [Swift.String: [UInt8]]?

        public init(arguments: [[UInt8]] = [], environment: [Swift.String: [UInt8]]? = nil) {
            self.arguments = arguments
            self.environment = environment
        }
    }
}
