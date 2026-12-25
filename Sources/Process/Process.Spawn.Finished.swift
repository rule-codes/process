extension Process.Spawn {

    public struct Finished<Value> {

        public let status: Process.Status

        public let expired: Swift.Bool

        public let value: Value
    }
}

extension Process.Spawn.Finished: Sendable where Value: Sendable {}
extension Process.Spawn.Finished: Swift.Equatable where Value: Swift.Equatable {}
extension Process.Spawn.Finished: Swift.Hashable where Value: Swift.Hashable {}
