#if IO && !os(Windows)

    import Byte
    import Clock_Concurrency
    import ISO_9945_Kernel_Process
    import Process
    import Process_Current
    import Stream
    import Stream_Test_Support
    import Testing
    import Thread_Event_Stream

    @Suite
    struct `Process.Spawn.running Tests` {}

    extension `Process.Spawn.running Tests` {
        struct Boom: Swift.Error, Equatable {}

        static func shell(
            _ script: Swift.String,
            stdin: Process.Stream = .inherit,
            stderr: Process.Stream = .inherit,
            timeout: Swift.Duration? = nil,
            group: Process.Spawn.Group = .inherited
        ) -> Process.Spawn.Configuration {
            .init(
                executable: "/bin/sh",
                arguments: ["-c", script],
                stdin: stdin,
                stdout: .pipe,
                stderr: stderr,
                timeout: timeout,
                group: group
            )
        }

        static func line(_ child: inout Process.Child) async throws -> Swift.String {
            var said: [Swift.UInt8] = []
            var output = child.output.take()!
            while said.last != 10 {
                let next = try await Stream.Laws.read(once: &output, maximum: 1)
                said += next.bytes.map { Swift.UInt8(bitPattern: $0) }
                if next.ended { break }
            }
            child.output = consume output
            return Swift.String(decoding: said.dropLast(), as: UTF8.self)
        }

        static func reaped(_ id: ISO.`9945`.Kernel.Process.ID) -> Swift.Bool {
            do throws(ISO.`9945`.Kernel.Process.Error) {
                try ISO.`9945`.Kernel.Process.Kill.kill(id, .init(rawValue: 0))
                return false
            } catch {
                return true
            }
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

    extension `Process.Spawn.running Tests` {
        #if os(Linux)
            @Test
            func `the child's process descriptor names the child's id`() async throws {
                let finished = try await Process.Spawn.running(Self.shell("exec sleep 60")) { child throws in
                    let search = "cat /proc/$PPID/fdinfo/* 2>/dev/null | grep -c \"^Pid:.\(child.id)$\""
                    return try Process.Spawn.run(Self.shell(search)).stdout
                }
                #expect(finished.value != Array("0\n".utf8))
            }
        #endif

        @Test
        func `a signal reaches the running child, and nothing once it is reaped`() async throws {
            let script = "trap 'echo one; exit 5' USR1; echo ready; while :; do sleep 0.05; done"
            let finished = try await Process.Spawn.running(Self.shell(script)) { child throws in
                #expect(try await Self.line(&child) == "ready")
                #expect(try child.control.signal(.user1))
                #expect(try await Self.line(&child) == "one")
                try await child.exited()
                #expect(try child.control.signal(group: .kill) == false)
                return child.control
            }
            #expect(finished.status == .exited(code: 5))
            #expect(try finished.value.signal(.kill) == false)
        }

        @Test
        func `a child that ignores the first signal gets the next after its wait, on the clock given`() async throws {
            let (sleeps, sleeping) = AsyncStream.makeStream(of: Swift.Void.self)
            let clock = Announced(sleeps: sleeping)
            let script = "trap '' TERM; trap 'exit 7' INT; echo ready; while :; do sleep 0.05; done"
            let ending = Process.Spawn.Ending([
                .init(.terminate, wait: .seconds(30)),
                .init(.interrupt, wait: .seconds(30)),
            ])
            let scope = Task {
                try await Process.Spawn.running(Self.shell(script), ending: ending, clock: clock) { child throws in
                    #expect(try await Self.line(&child) == "ready")
                }.status
            }
            var sleeper = sleeps.makeAsyncIterator()
            _ = await sleeper.next()
            await clock.clock.advance(by: .seconds(30))
            #expect(try await scope.value == .exited(code: 7))
        }

        @Test
        func `a sequence that the child outlives is closed by kill`() async throws {
            let script = "trap '' TERM; echo ready; while :; do sleep 0.05; done"
            let finished = try await Process.Spawn.running(Self.shell(script), ending: .init([])) { child throws in
                #expect(try await Self.line(&child) == "ready")
            }
            #expect(finished.status == .signaled(signal: 9))
        }

        @Test
        func `the time limit ends the child by the caller's sequence, on the clock given`() async throws {
            let (sleeps, sleeping) = AsyncStream.makeStream(of: Swift.Void.self)
            let clock = Announced(sleeps: sleeping)
            let script = "trap 'exit 8' INT; echo ready; while :; do sleep 0.05; done"
            let (readies, ready) = AsyncStream.makeStream(of: Swift.Void.self)
            let scope = Task {
                try await Process.Spawn.running(
                    Self.shell(script, timeout: .seconds(600)),
                    ending: .init([.init(.interrupt, wait: .seconds(30))]),
                    clock: clock
                ) { child throws in
                    #expect(try await Self.line(&child) == "ready")
                    ready.yield()
                    try await child.exited()
                }
            }
            var iterator = readies.makeAsyncIterator()
            _ = await iterator.next()
            var sleeper = sleeps.makeAsyncIterator()
            _ = await sleeper.next()
            await clock.clock.advance(by: .seconds(600))
            let finished = try await scope.value
            #expect(finished.status == .exited(code: 8))
            #expect(finished.expired)
        }

        @Test
        func `a time limit that passes after the child's end is no expiry`() async throws {
            let clock = Clock.Test()
            let (sleeps, sleeping) = AsyncStream.makeStream(of: Swift.Void.self)
            let announced = Announced(sleeps: sleeping, clock: clock)
            let finished = try await Process.Spawn.running(Self.shell("exit 4", timeout: .seconds(600)), clock: announced) { child throws in
                var sleeper = sleeps.makeAsyncIterator()
                _ = await sleeper.next()
                try await child.exited()
                await clock.advance(by: .seconds(600))
            }
            #expect(finished.status == .exited(code: 4))
            #expect(!finished.expired)
        }

        @Test
        func `a grandchild in the child's own group ends with the scope`() async throws {
            let script = "(trap '' TERM; exec sleep 60) & echo $!; wait"
            let finished = try await Process.Spawn.running(Self.shell(script, group: .own)) { child throws in
                let grandchild = try await Self.line(&child)
                #expect(try child.control.signal(group: .init(rawValue: 0)))
                return grandchild
            }
            let watch = "while s=$(ps -o stat= -p \(finished.value)) && [ \"${s#Z}\" = \"$s\" ]; do sleep 0.01; done"
            #expect(try Process.Spawn.run(Self.shell(watch)).status == .exited(code: 0))
        }

        @Test
        func `many scopes leave no open descriptor and no thread behind`() async throws {
            func run() async throws {
                _ = try await Process.Spawn.running(Self.shell("echo hi", stdin: .pipe, stderr: .pipe)) { _ throws(Boom) in }
            }
            try await run()
            let before = try #require(Process.Usage.current)
            for _ in 0..<200 { try await run() }
            let after = try #require(Process.Usage.current)
            #expect(try #require(after.descriptors) < #require(before.descriptors).add.exact(150))
            #expect(try #require(after.threads) < #require(before.threads).add.exact(50))
        }
    }

#endif
