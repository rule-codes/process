extension Process.Spawn {

    public struct Finished<Value> {

        public let status: Process.Status

        public let expired: Swift.Bool

        public let value: Value
    }
}

extension Process.Spawn.Finished: Sendable where Value: Sendable {}
