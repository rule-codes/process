public import Cardinal
public import Path

#if !os(Windows)
    public import Kernel
#else
    public import Windows_Kernel_Process
#endif

#if os(macOS)
    public import Apple_Darwin_Kernel
#endif

extension Process.Spawn {

    public struct Configuration: Sendable {

        public let executable: Swift.String

        public var bytes: Process.Spawn.Bytes

        public var name: [UInt8]?

        public var changes: [Swift.String: [UInt8]?] = [:]

        public var lookup: Process.Spawn.Lookup = .caller

        public var session: Swift.Bool = false

        #if os(Windows)
            public var windows = Microsoft.Windows32.Kernel.Process.Spawn.Options()
        #endif

        #if !os(Windows)
            public var identity: ISO.`9945`.Kernel.Process.Spawn.Identity?
        #endif

        #if os(macOS)
            public var quality: Apple.Darwin.Kernel.Thread.QoS?
        #endif

        public let stdin: Process.Stream

        public let stdout: Process.Stream

        public let stderr: Process.Stream

        public let directory: Path::Path?

        public let timeout: Swift.Duration?

        public let grace: Swift.Duration

        public var group: Process.Spawn.Group

        public let limit: Cardinal?

        public init(
            executable: Swift.String,
            arguments: [Swift.String] = [],
            environment: [Swift.String: Swift.String]? = nil,
            stdin: Process.Stream = .inherit,
            stdout: Process.Stream = .inherit,
            stderr: Process.Stream = .inherit,
            directory: Path::Path? = nil,
            timeout: Swift.Duration? = nil,
            grace: Swift.Duration = Self.grace,
            group: Process.Spawn.Group = .inherited,
            limit: Cardinal? = nil
        ) {
            self.executable = executable
            self.bytes = Process.Spawn.Bytes(
                arguments: arguments.map { Swift.Array($0.utf8) },
                environment: environment?.mapValues { Swift.Array($0.utf8) }
            )
            self.stdin = stdin
            self.stdout = stdout
            self.stderr = stderr
            self.directory = directory
            self.timeout = timeout
            self.grace = grace
            self.group = group
            self.limit = limit
        }
    }
}

extension Process.Spawn.Configuration {

    public var arguments: [Swift.String] {
        get { bytes.arguments.map { Swift.String(decoding: $0, as: UTF8.self) } }
        set { bytes.arguments = newValue.map { Swift.Array($0.utf8) } }
    }

    public var environment: [Swift.String: Swift.String]? {
        get { bytes.environment?.mapValues { Swift.String(decoding: $0, as: UTF8.self) } }
        set { bytes.environment = newValue?.mapValues { Swift.Array($0.utf8) } }
    }
}

extension Process.Spawn.Configuration {

    public static let grace: Swift.Duration = .seconds(5)
}

extension Process.Spawn.Configuration: Swift.Equatable {}
extension Process.Spawn.Configuration: Swift.Hashable {}
