extension Process {

    public struct Output: Sendable, Equatable {

        public let status: Process.Status

        public let stdout: [UInt8]?

        public let stderr: [UInt8]?

        public var expired: Swift.Bool = false

        public init(
            status: Process.Status,
            stdout: [UInt8]? = nil,
            stderr: [UInt8]? = nil
        ) {
            self.status = status
            self.stdout = stdout
            self.stderr = stderr
        }
    }
}

extension Process.Output {
    internal init(
        status: Process.Status,
        stdout: [UInt8]? = nil,
        stderr: [UInt8]? = nil,
        expired: Swift.Bool
    ) {
        self.init(status: status, stdout: stdout, stderr: stderr)
        self.expired = expired
    }
}

extension Process.Output: Swift.Hashable {}
