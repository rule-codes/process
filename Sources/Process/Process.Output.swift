internal import Standard_Library_Extensions

extension Process {

    public struct Output: Sendable, Equatable {

        public let status: Process.Status

        public let stdout: [UInt8]?

        public let stderr: [UInt8]?

        public var expired: Swift.Bool = false

        public var overflowed: Process.Output.Overflow = []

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
        expired: Swift.Bool,
        overflowed: Process.Output.Overflow = []
    ) {
        self.init(status: status, stdout: stdout, stderr: stderr)
        self.expired = expired
        self.overflowed = overflowed
    }
}

extension Process.Output: Swift.Hashable {}

extension Process.Output {

    public var succeeded: Swift.Bool { status == .exited(code: 0) && overflowed.isEmpty }

    public var signaled: Swift.Bool {
        if case .signaled = status { true } else { false }
    }

    public var output: Swift.String { Swift.String(decoding: stdout ?? [], as: UTF8.self) }

    public var error: Swift.String { Swift.String(decoding: stderr ?? [], as: UTF8.self) }

    public var exit: Swift.String {
        switch status {
        case .exited(let code): "exit status \(code)"
        case .signaled(let signal): "ended by signal \(signal)"
        case .stopped(let signal): "stopped by signal \(signal)"
        }
    }

    public var said: Swift.String {
        [error, output]
            .map { Swift.String($0.trimming(where: \.isWhitespace)) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    public var tail: Swift.String {
        (error + output).split(separator: "\n").suffix(15).joined(separator: "\n")
    }
}
