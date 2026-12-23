#if Interface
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
            do throws(Process.Error) {
                return try running(configuration(arguments, in: directory, streams: streams))
            } catch {
                return Process.Output(
                    status: .exited(code: 127),
                    stdout: [],
                    stderr: Array("\(arguments.first ?? ""): \(error)".utf8)
                )
            }
        }
    }

    #if os(Windows)
        extension Process.Program {

            private func configuration(
                _ arguments: [Swift.String],
                in directory: Path::Path?,
                streams: Process.Stream
            ) throws(Process.Error) -> Process.Spawn.Configuration {
                let list = path.map(\.string).joined(separator: ";")
                var environment = Process.Spawn.environment().filter { $0.key.uppercased() != "PATH" }
                environment["PATH"] = list
                var words = arguments[...]
                while let word = words.first, let equals = word.firstIndex(of: "="), equals != word.startIndex {
                    environment[Swift.String(word[..<equals])] = Swift.String(word[word.index(after: equals)...])
                    words.removeFirst()
                }
                guard let name = words.first else { throw .executableNotFound("") }
                return Process.Spawn.Configuration(
                    executable: try Process.Spawn.Executable.resolve(name, in: list),
                    arguments: Array(words.dropFirst()),
                    environment: environment,
                    stdout: streams,
                    stderr: streams,
                    directory: directory
                )
            }
        }
    #else
        extension Process.Program {

            private func configuration(
                _ arguments: [Swift.String],
                in directory: Path::Path?,
                streams: Process.Stream
            ) throws(Process.Error) -> Process.Spawn.Configuration {
                Process.Spawn.Configuration(
                    executable: "/usr/bin/env",
                    arguments: ["PATH=\(path.map(\.string).joined(separator: ":"))"] + arguments,
                    stdout: streams,
                    stderr: streams,
                    directory: directory
                )
            }
        }
    #endif
#endif
