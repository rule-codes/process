#if IO && os(Windows)

    import Byte
    import Clock_Concurrency
    import Either
    import Path
    import Process
    import Stream
    import Stream_Test_Support
    import Testing
    import Thread_Completion_Stream
    import WinSDK

    @Suite
    struct `Process.Spawn.running.Windows Tests` {}

    extension `Process.Spawn.running.Windows Tests` {
        typealias Shared = `Process.Spawn.running.Shared Tests`

        static let powershell = #"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"#

        static func shell(
            _ script: Swift.String,
            stdin: Process.Stream = .inherit,
            stdout: Process.Stream = .pipe,
            stderr: Process.Stream = .inherit,
            timeout: Swift.Duration? = nil,
            group: Process.Spawn.Group = .inherited,
            limit: Cardinal? = nil
        ) -> Process.Spawn.Configuration {
            .init(
                executable: powershell,
                arguments: ["-NoProfile", "-NonInteractive", "-Command", script],
                stdin: stdin,
                stdout: stdout,
                stderr: stderr,
                timeout: timeout,
                group: group,
                limit: limit
            )
        }

        static func line(_ reader: inout Kernel.Descriptor.Reader) async throws -> Swift.String {
            var said: [Swift.UInt8] = []
            while said.last != 10 {
                let next = try await Stream.Laws.read(once: &reader, maximum: 1)
                said += next.bytes.map { Swift.UInt8(bitPattern: $0) }
                if next.ended { break }
            }
            return Swift.String(decoding: said.filter { $0 != 10 && $0 != 13 }, as: UTF8.self)
        }

        static func text(_ bytes: [Swift.UInt8]?) -> Swift.String {
            Swift.String(decoding: bytes ?? [], as: UTF8.self)
        }

        struct Announced: Swift.Clock {
            let clock = Clock.Test()
            let sleeps: AsyncStream<Swift.Void>.Continuation

            var now: Clock.Test.Instant { clock.now }

            var minimumResolution: Swift.Duration { .zero }

            func sleep(until deadline: Clock.Test.Instant, tolerance: Swift.Duration?) async throws {
                sleeps.yield()
                try await clock.sleep(until: deadline, tolerance: tolerance)
            }
        }
    }

    extension `Process.Spawn.running.Windows Tests` {
        @Test(.timeLimit(.minutes(2)))
        func `the time limit ends the child by the caller's sequence, closed by a kill, on the clock given`() async throws {
            let (sleeps, sleeping) = AsyncStream.makeStream(of: Swift.Void.self)
            let clock = Announced(sleeps: sleeping)
            let (readies, ready) = AsyncStream.makeStream(of: Swift.Void.self)
            let pinging = Process.Spawn.Configuration(
                executable: #"C:\Windows\System32\PING.EXE"#,
                arguments: ["-t", "127.0.0.1"],
                stdout: .pipe,
                timeout: .seconds(600),
                group: .own
            )
            let scope = Task {
                try await Process.Spawn.running(
                    pinging,
                    ending: .init([.init(.interrupt, wait: .seconds(30))]),
                    clock: clock
                ) { child throws in
                    var output = child.output.take()!
                    _ = try await Self.line(&output)
                    ready.yield()
                    try await child.exited()
                }
            }
            var iterator = readies.makeAsyncIterator()
            _ = await iterator.next()
            var sleeper = sleeps.makeAsyncIterator()
            _ = await sleeper.next()
            await clock.clock.advance(by: .seconds(600))
            _ = await sleeper.next()
            await clock.clock.advance(by: .seconds(30))
            let finished = try await scope.value
            #expect(finished.status == .exited(code: 1))
            #expect(finished.expired)
        }

        @Test(.timeLimit(.minutes(2)))
        func `an interrupt reaches a child in its own group and no other, and nothing once it is reaped`() async throws {
            let finished = try await Process.Spawn.running(Shared.sleeper) { child throws in
                #expect(try child.control.signal(.interrupt) == false)
                return child.control
            }
            #expect(try finished.value.signal(.interrupt) == false)
            #expect(try finished.value.terminate() == false)
        }

        @Test(.timeLimit(.minutes(2)))
        func `a grandchild in the child's own group ends with the scope`() async throws {
            let script = "(Start-Process ping -ArgumentList '-t','127.0.0.1' -WindowStyle Hidden -PassThru).Id; Start-Sleep 60"
            let finished = try await Process.Spawn.running(Self.shell(script, group: .own)) { child throws in
                var output = child.output.take()!
                return try await Self.line(&output)
            }
            let id = try #require(Shared.ID(finished.value))
            if let grandchild = unsafe OpenProcess(DWORD(SYNCHRONIZE), false, id) {
                #expect(unsafe WaitForSingleObject(grandchild, 10_000) == DWORD(WAIT_OBJECT_0))
                _ = unsafe CloseHandle(grandchild)
            }
        }

        @Test(.timeLimit(.minutes(5)))
        func `collected output takes bytes as stdin, more than a pipe holds in both directions`() async throws {
            let sent = [Swift.UInt8](Stream.Laws.pattern(4_194_304).map { Swift.UInt8(bitPattern: $0) })
            let output = try await Process.Spawn.output(
                of: Self.shell(
                    "[Console]::OpenStandardInput().CopyTo([Console]::OpenStandardOutput())",
                    stdin: .bytes(sent)
                )
            )
            #expect(output.stdout == sent)
            #expect(output.status == .exited(code: 0))
        }

        @Test(.timeLimit(.minutes(2)))
        func `the async wait answers with the exit code`() async throws {
            let handle = try Process.Spawn.spawn(
                .init(executable: #"C:\Windows\System32\cmd.exe"#, arguments: ["/D", "/C", "exit 5"])
            )
            #expect(try await handle.wait() == .exited(code: 5))
        }

        @Test(.timeLimit(.minutes(2)))
        func `a child that stops reading its bytes early is no failure`() async throws {
            let output = try await Process.Spawn.output(
                of: Self.shell("exit 0", stdin: .bytes([Swift.UInt8](repeating: 120, count: 4_194_304)))
            )
            #expect(output.status == .exited(code: 0))
        }

        @Test(.timeLimit(.minutes(2)))
        func `a child that writes without end meets the limit`() async throws {
            var endless = Shared.endless
            endless = .init(executable: endless.executable, arguments: endless.arguments, stdout: .pipe, limit: 1000)
            let output = try await Process.Spawn.output(of: endless)
            #expect(output.stdout?.count == 1000)
            #expect(output.overflowed == .stdout)
            #expect(!output.succeeded)
        }

        @Test(.timeLimit(.minutes(2)))
        func `the time limit and cancellation end collected output`() async throws {
            let expired = try await Process.Spawn.output(
                of: Self.shell("Start-Sleep 60", timeout: .milliseconds(500))
            )
            #expect(expired.expired)
            #expect(expired.status == .signaled(signal: 9))
            let sleeping = Self.shell("Start-Sleep 60")
            let task = Task {
                do throws(Process.Error) {
                    _ = try await Process.Spawn.output(of: sleeping)
                    return false
                } catch {
                    return error == .cancelled
                }
            }
            task.cancel()
            #expect(await task.value)
        }

        @Test(.timeLimit(.minutes(5)))
        func `each stream goes to the null device, a file, a lent handle or the other stream`() async throws {
            let script = "[Console]::Out.Write('out'); [Console]::Error.Write('err')"
            let silent = try await Process.Spawn.output(of: Self.shell(script, stdout: .null, stderr: .pipe))
            #expect(silent.stdout == nil)
            #expect(Self.text(silent.stderr) == "err")
            let joined = try await Process.Spawn.output(of: Self.shell(script, stderr: .stdout))
            #expect(Self.text(joined.stdout) == "outerr")
            #expect(joined.stderr == nil)

            let path = try Path::Path(validating: "process-redirection-\(UInt32.random(in: .min ... .max)).txt")
            defer { _ = path.string.withCString(encodedAs: UTF16.self) { unsafe DeleteFileW($0) } }
            _ = try await Process.Spawn.output(of: Self.shell(script, stdout: .file(path, .write), stderr: .pipe))
            _ = try await Process.Spawn.output(of: Self.shell(script, stdout: .file(path, .append), stderr: .pipe))
            let copied = try await Process.Spawn.output(
                of: Self.shell("[Console]::Out.Write([Console]::In.ReadToEnd())", stdin: .file(path, .read))
            )
            #expect(Self.text(copied.stdout) == "outout")

            let held = try Kernel.File.Open.open(path: path.view, mode: .write, permissions: .standard, options: [.append])
            for _ in 0..<2 {
                _ = try await Process.Spawn.output(
                    of: Self.shell(script, stdout: .descriptor(.init(held)), stderr: .pipe)
                )
            }
            let lent = try await Process.Spawn.output(
                of: Self.shell("[Console]::Out.Write([Console]::In.ReadToEnd())", stdin: .file(path, .read))
            )
            #expect(Self.text(lent.stdout) == "outoutoutout")
        }

        @Test(.timeLimit(.minutes(5)))
        func `the blocking form takes the same redirections`() throws {
            let script = "[Console]::Out.Write('out'); [Console]::Error.Write('err')"
            let joined = try Process.Spawn.run(Self.shell(script, stderr: .stdout))
            #expect(Self.text(joined.stdout) == "outerr")
            let silent = try Process.Spawn.run(Self.shell(script, stdout: .null, stderr: .pipe))
            #expect(silent.stdout == nil)
            #expect(Self.text(silent.stderr) == "err")
            let handle = try Process.Spawn.spawn(Self.shell(script, stdout: .null, stderr: .null))
            #expect(try handle.wait() == .exited(code: 0))
        }

        @Test(.timeLimit(.minutes(5)))
        func `many collected outputs at once leave no handle open`() async throws {
            let both = Shared.both
            _ = try await Process.Spawn.output(of: both)
            let before = try Shared.open()
            try await withThrowingTaskGroup(of: Swift.Void.self) { group in
                for _ in 0..<100 {
                    group.addTask {
                        let output = try await Process.Spawn.output(of: both)
                        #expect(Self.text(output.stdout) == "out\r\n")
                    }
                }
                try await group.waitForAll()
            }
            while try Shared.open() >= before + 150 { try await Task.sleep(for: .milliseconds(100)) }
        }
    }

#endif
