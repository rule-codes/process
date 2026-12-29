#if IO

    import Byte
    import Clock_Concurrency
    import Either
    import Process
    import Process_Current
    import Stream
    import Stream_Test_Support
    import Testing
    #if !os(Windows)
        import ISO_9945_Kernel_Process
        import Thread_Event_Stream
    #else
        import Thread_Completion_Stream
        import WinSDK
    #endif

    @Suite
    struct `Process.Spawn.running.Shared Tests` {}

    extension `Process.Spawn.running.Shared Tests` {
        struct Boom: Swift.Error, Equatable {}

        #if !os(Windows)
            typealias ID = ISO.`9945`.Kernel.Process.ID

            static func shell(
                _ script: Swift.String,
                stdin: Process.Stream = .inherit,
                stderr: Process.Stream = .inherit
            ) -> Process.Spawn.Configuration {
                .init(executable: "/bin/sh", arguments: ["-c", script], stdin: stdin, stdout: .pipe, stderr: stderr)
            }

            static var endless: Process.Spawn.Configuration { shell("exec yes") }
            static var sleeper: Process.Spawn.Configuration { shell("exec sleep 60") }
            static var copier: Process.Spawn.Configuration { shell("exec cat", stdin: .pipe) }
            static var both: Process.Spawn.Configuration { shell("echo out; echo err >&2", stderr: .pipe) }
            static var brief: Process.Spawn.Configuration { shell("echo hi", stdin: .pipe, stderr: .pipe) }
            static let newline = "\n"
            static let ended = Process.Status.signaled(signal: 15)
            static var quitter: Process.Spawn.Configuration {
                .init(executable: "/bin/sh", arguments: ["-c", "exit 4"], stdout: .pipe, timeout: .seconds(600))
            }

            static func reaped(_ id: ID) -> Swift.Bool {
                do throws(ISO.`9945`.Kernel.Process.Error) {
                    try ISO.`9945`.Kernel.Process.Kill.kill(id, .init(rawValue: 0))
                    return false
                } catch {
                    return true
                }
            }

            static func open() throws -> Swift.Int {
                Swift.Int(clamping: try #require(Process.Usage.current?.descriptors))
            }
        #else
            typealias ID = Swift.UInt32

            static func command(
                _ line: Swift.String,
                stdin: Process.Stream = .inherit,
                stderr: Process.Stream = .inherit
            ) -> Process.Spawn.Configuration {
                .init(
                    executable: #"C:\Windows\System32\cmd.exe"#,
                    arguments: ["/D", "/C", line],
                    stdin: stdin,
                    stdout: .pipe,
                    stderr: stderr
                )
            }

            static var endless: Process.Spawn.Configuration { command("for /L %i in (0,0,1) do @echo y") }
            static var sleeper: Process.Spawn.Configuration {
                .init(
                    executable: #"C:\Windows\System32\waitfor.exe"#,
                    arguments: ["/T", "60", "ProcessRunning\(UInt32.random(in: .min ... .max))"],
                    stdout: .pipe
                )
            }
            static var copier: Process.Spawn.Configuration {
                .init(
                    executable: #"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"#,
                    arguments: [
                        "-NoProfile", "-NonInteractive", "-Command",
                        "[Console]::OpenStandardInput().CopyTo([Console]::OpenStandardOutput())",
                    ],
                    stdin: .pipe,
                    stdout: .pipe
                )
            }
            static var both: Process.Spawn.Configuration { command("(echo out)&(echo err)1>&2", stderr: .pipe) }
            static var brief: Process.Spawn.Configuration { command("echo hi", stdin: .pipe, stderr: .pipe) }
            static let newline = "\r\n"
            static let ended = Process.Status.exited(code: 1)
            static var quitter: Process.Spawn.Configuration {
                .init(
                    executable: #"C:\Windows\System32\cmd.exe"#,
                    arguments: ["/D", "/C", "exit 4"],
                    stdout: .pipe,
                    timeout: .seconds(600)
                )
            }

            static func reaped(_ id: ID) -> Swift.Bool {
                guard let process = unsafe OpenProcess(DWORD(PROCESS_QUERY_LIMITED_INFORMATION), false, id) else {
                    return true
                }
                defer { _ = unsafe CloseHandle(process) }
                var code: DWORD = 0
                return unsafe GetExitCodeProcess(process, &code) && code != DWORD(STILL_ACTIVE)
            }

            static func open() throws -> Swift.Int {
                var count: DWORD = 0
                try #require(unsafe GetProcessHandleCount(GetCurrentProcess(), &count))
                return Swift.Int(count)
            }
        #endif

        static func rest(_ reader: inout Kernel.Descriptor.Reader) async -> Swift.String {
            let got = await Stream.Laws.collect(&reader, chunk: 4096)
            return Swift.String(decoding: got.bytes.map { Swift.UInt8(bitPattern: $0) }, as: UTF8.self)
        }

        struct Announced: Swift.Clock {
            let sleeps: AsyncStream<Swift.Void>.Continuation
            var clock = Clock.Test()

            var now: Clock.Test.Instant { clock.now }

            var minimumResolution: Swift.Duration { .zero }

            func sleep(until deadline: Clock.Test.Instant, tolerance: Swift.Duration?) async throws {
                sleeps.yield()
                try await clock.sleep(until: deadline, tolerance: tolerance)
            }
        }
    }

    extension `Process.Spawn.running.Shared Tests` {
        @Test(.timeLimit(.minutes(2)))
        func `the scope reaps a child whose body never reads what it writes without end`() async throws {
            let finished = try await Process.Spawn.running(Self.endless) { child throws(Boom) in child.id }
            #expect(finished.status == Self.ended)
            #expect(!finished.expired)
            #expect(Self.reaped(finished.value))
        }

        @Test
        func `a time limit that passes after the child's end is no expiry`() async throws {
            let (sleeps, sleeping) = AsyncStream.makeStream(of: Swift.Void.self)
            let clock = Announced(sleeps: sleeping)
            let finished = try await Process.Spawn.running(Self.quitter, clock: clock) { child throws in
                var sleeper = sleeps.makeAsyncIterator()
                _ = await sleeper.next()
                try await child.exited()
                await clock.clock.advance(by: .seconds(600))
            }
            #expect(finished.status == .exited(code: 4))
            #expect(!finished.expired)
        }

        @Test(.timeLimit(.minutes(2)))
        func `a body that throws ends and reaps the child, and its error comes out`() async throws {
            var id: ID?
            do throws(Either<Process.Error, Boom>) {
                _ = try await Process.Spawn.running(Self.sleeper) { child throws(Boom) -> Swift.Int in
                    id = child.id
                    throw Boom()
                }
                Issue.record("the body's error did not come out")
            } catch {
                #expect(error.right == Boom())
            }
            #expect(Self.reaped(try #require(id)))
        }

        @Test(.timeLimit(.minutes(2)))
        func `cancellation in the middle ends and reaps the child`() async throws {
            let (ids, started) = AsyncStream.makeStream(of: ID.self)
            let sleeper = Self.sleeper
            let scope = Task {
                do throws(Either<Process.Error, Process.Error>) {
                    _ = try await Process.Spawn.running(sleeper) { child throws(Process.Error) in
                        started.yield(child.id)
                        try await child.exited()
                    }
                    return false
                } catch {
                    return true
                }
            }
            var iterator = ids.makeAsyncIterator()
            let id = try #require(await iterator.next())
            scope.cancel()
            #expect(await scope.value)
            #expect(Self.reaped(id))
        }

        @Test(.timeLimit(.minutes(2)))
        func `more than a pipe holds goes to stdin and comes back on stdout, and an early close ends the input`() async throws {
            let sent = Stream.Laws.pattern(4_194_304)
            let finished = try await Process.Spawn.running(Self.copier) { child throws in
                let input = child.input.take()!
                var output = child.output.take()!
                let (got, failure) = await Stream.Laws.alongside(&output, chunk: 65_536, input) { writer in
                    await Stream.Laws.finish(writer, sending: sent)
                }
                #expect(failure == nil)
                await output.close()
                try await child.exited()
                return got.bytes
            }
            #expect(finished.value == sent)
            #expect(finished.status == .exited(code: 0))
        }

        @Test(.timeLimit(.minutes(2)))
        func `stdout and stderr are read each on its own`() async throws {
            let finished = try await Process.Spawn.running(Self.both) { child throws in
                var output = child.output.take()!
                var errors = child.errors.take()!
                let printed = await Self.rest(&output)
                let complained = await Self.rest(&errors)
                await output.close()
                await errors.close()
                try await child.exited()
                return [printed, complained]
            }
            #expect(finished.value == ["out\(Self.newline)", "err\(Self.newline)"])
            #expect(finished.status == .exited(code: 0))
        }

        @Test(.timeLimit(.minutes(5)))
        func `many children run at once, and leave nothing open behind`() async throws {
            let brief = Self.brief
            @Sendable func run() async throws {
                _ = try await Process.Spawn.running(brief) { _ throws(Boom) in }
            }
            try await run()
            let before = try Self.open()
            try await withThrowingTaskGroup(of: Swift.Void.self) { group in
                for _ in 0..<100 { group.addTask { try await run() } }
                try await group.waitForAll()
            }
            while try Self.open() >= before + 150 { try await Task.sleep(for: .milliseconds(100)) }
        }

        @Test(.timeLimit(.minutes(1)))
        func `bytes as stdin and a limit are refused`() async {
            let executable = Self.both.executable
            for configuration in [
                Process.Spawn.Configuration(executable: executable, stdin: .bytes([1]), stdout: .pipe),
                Process.Spawn.Configuration(executable: executable, stdout: .pipe, limit: 1),
            ] {
                do throws(Either<Process.Error, Boom>) {
                    _ = try await Process.Spawn.running(configuration) { _ throws(Boom) in }
                    Issue.record("not refused")
                } catch {
                    #expect(error.left == .streamPolicyUnsupported)
                }
            }
        }
    }

#endif
