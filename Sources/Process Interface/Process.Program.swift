#if Interface && !os(Windows)
    public import Path
    public import Process

    extension Process {

        public struct Program: Sendable {

            public let running: Process.Running

            public let path: [Path::Path]

            public init(running: Process.Running, path: [Path::Path]) {
                self.running = running
                self.path = path
            }
        }
    }

    extension Process.Program {

        public func run(
            _ arguments: [Swift.String],
            in directory: Path::Path? = nil,
            streams: Process.Stream = .pipe
        ) -> Process.Output {
            let configuration = Process.Spawn.Configuration(
                executable: "/usr/bin/env",
                arguments: ["PATH=\(path.map(\.string).joined(separator: ":"))"] + arguments,
                stdout: streams,
                stderr: streams,
                directory: directory
            )
            do throws(Process.Error) {
                return try running(configuration)
            } catch {
                return Process.Output(
                    status: .exited(code: 127),
                    stdout: [],
                    stderr: Array("\(arguments.first ?? ""): \(error)".utf8)
                )
            }
        }
    }
#endif
