#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import Process
    import Testing

    extension Allocations {
        // WHY: never mutated after init; the count reads it so the call is not folded at compile time.
        nonisolated(unsafe) static let program: Swift.String = "/bin/true"

        static var quiet: Process.Spawn.Configuration {
            .init(executable: program, environment: [:])
        }

        @Test(.timeLimit(.minutes(1)))
        func `Process.Spawn.Executable.resolve returns a path as it is given`() {
            Self.record("Process.Spawn.Executable.resolve(_:)", expected: 0) {
                do { Benchmark.consume(try Process.Spawn.Executable.resolve(Self.program)) } catch {}
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `Process.Spawn.spawn starts a child`() {
            let configuration = Self.quiet
            // CEILING: The call builds the program's argument list for the system, and the handle keeps the child in a class.
            Self.record("Process.Spawn.spawn(_:)", expected: 5) {
                do {
                    let handle = try Process.Spawn.spawn(configuration)
                    Benchmark.consume(try handle.wait())
                } catch {}
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `Process.Spawn.run waits for the child`() {
            let configuration = Self.quiet
            // CEILING: The call builds the program's argument list for the system, and the child is kept while it is waited for.
            Self.record("Process.Spawn.run(_:)", expected: 5) {
                do { Benchmark.consume(try Process.Spawn.run(configuration)) } catch {}
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `Process.Spawn.run collects both streams`() {
            let configuration = Process.Spawn.Configuration(
                executable: Self.program,
                arguments: ["a", "b"],
                environment: [:],
                stdout: .pipe,
                stderr: .pipe
            )
            // CEILING: Beside the argument list and the child, both pipes are read into one buffer through one poll list.
            Self.record("Process.Spawn.run(_:) collecting both streams", expected: 10) {
                do { Benchmark.consume(try Process.Spawn.run(configuration)) } catch {}
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `Process.Spawn.output waits without a thread`() async {
            let configuration = Self.quiet
            // CEILING: Beside the argument list and the child, the call registers its wait on the shared event actor.
            await Self.record("Process.Spawn.output(of:)", expected: 15) {
                do { Benchmark.consume(try await Process.Spawn.output(of: configuration)) } catch {}
            }
        }
    }
#endif
