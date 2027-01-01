#if IO && os(Linux)

    import Either
    import ISO_9945_C_Library
    import ISO_9945_Kernel_Process
    import Path
    import Process_Current
    import Standard_Library_Extensions_Test_Support
    import Testing
    import Thread_Event_Stream
    import Synchronization
    @testable import Process

    @Suite(.hang)
    struct `Process.Spawn.Scarcity Tests` {
        static func cat(limit: Cardinal? = 100, stdin: Process.Stream = .bytes([1, 2])) throws -> Process.Spawn.Configuration {
            .init(
                executable: "/bin/cat",
                stdin: stdin,
                stdout: .pipe,
                stderr: .pipe,
                directory: try Path::Path(validating: "/usr"),
                timeout: .seconds(60),
                limit: limit
            )
        }

        static func allow(_ count: rlim_t) throws {
            var limit = rlimit()
            try #require(unsafe getrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &limit) == 0)
            limit.rlim_cur = Swift.min(count, limit.rlim_max)
            try #require(unsafe setrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &limit) == 0)
        }

        static func fill() throws {
            let last = dup(2)
            try #require(last > 2)
            try allow(rlim_t(last) + 1)
        }

        static var childless: Swift.Bool { waitpid(-1, nil, WNOHANG) == -1 && errno == ECHILD }

        static func open() throws -> Cardinal {
            let usage = try #require(Process.Usage.current)
            return try #require(usage.descriptors)
        }

        static func failures(_ run: () async throws -> Swift.Bool) async throws -> [Process.Error] {
            var failures: [Process.Error] = []
            for count in rlim_t(3)...200 {
                try allow(count)
                var ran = false
                do {
                    ran = try await run()
                } catch let error as Process.Error {
                    failures.append(error)
                } catch let error as Either<Process.Error, Never> {
                    failures.append(try #require(error.left))
                }
                try allow(1024)
                #expect(childless)
                if ran { return failures }
            }
            Issue.record("no child ran")
            return failures
        }

        static func short(_ run: () async throws -> Swift.Bool) async throws {
            let failures = try await failures(run)
            #expect(failures.count >= 5)
            for failure in failures {
                #expect(
                    [
                        .capture(.posix(EMFILE)), .capture(.posix(EINVAL)), .spawn(.spawn(.posix(EBADF))),
                        .events(.right(.platform(.posix(EMFILE)))),
                    ].contains(failure)
                )
            }
            let before = try open()
            for _ in 0..<8 { _ = try await Self.failures(run) }
            #expect(try open() < before.add.exact(8))
        }
    }

    extension `Process.Spawn.Scarcity Tests` {
        @Test
        func `a run that is short of descriptors fails with the system's code, and leaves no child and nothing open`() async {
            await #expect(processExitsWith: .success) {
                try await Self.short {
                    let output = try Process.Spawn.run(try Self.cat())
                    #expect(output.stdout == [1, 2])
                    return output.succeeded
                }
            }
        }

        @Test
        func `an awaited output that is short of descriptors fails the same way`() async {
            await #expect(processExitsWith: .success) {
                _ = try await Process.Spawn.output(of: .init(executable: "/bin/true"))
                try await Self.short {
                    let output = try await Process.Spawn.output(of: try Self.cat())
                    #expect(output.stdout == [1, 2])
                    return output.succeeded
                }
            }
        }

        @Test
        func `a scope that is short of descriptors never runs its body without a child`() async {
            await #expect(processExitsWith: .success) {
                _ = try await Process.Spawn.output(of: .init(executable: "/bin/true"))
                try await Self.short {
                    try await Process.Spawn.running(try Self.cat(limit: nil, stdin: .pipe)) { child throws(Never) in
                        child.output != nil && child.errors != nil && child.input != nil
                    }.value
                }
            }
        }

        @Test
        func `a scope without a descriptor for its child's end kills and reaps the child`() async {
            await #expect(processExitsWith: .success) {
                _ = try await Process.Spawn.output(of: .init(executable: "/bin/true"))
                try Self.fill()
                await #expect(throws: Either<Process.Error, Never>.left(.capture(.posix(EMFILE)))) {
                    try await Process.Spawn.running(`Process.Spawn.Child Tests`.sleeper()) { _ throws(Never) in }
                }
                #expect(Self.childless)
                try Self.allow(1024)
            }
        }

        @Test
        func `a watchdog without a descriptor for its child's end gives it its grace and kills it`() async {
            await #expect(processExitsWith: .success) {
                let child = try `Process.Spawn.Child Tests`.launch(`Process.Spawn.Child Tests`.sleeper(grace: .milliseconds(1)))
                let limit = Process.Spawn.Watchdog.Limit()
                let none = ISO.`9945`.Kernel.Poll.Entry(ISO.`9945`.Kernel.Descriptor.invalid, requested: [.input])
                try Self.fill()
                Process.Spawn._watchdogBody(shutdown: none, overflowed: none, child: child, timeout: .zero, limit: limit)
                try Self.allow(1024)
                let expired = limit.expired.load(ordering: .acquiring)
                #expect(expired)
                guard case .signaled = try child.reap() else {
                    Issue.record("the child was not ended")
                    return
                }
            }
        }

        @Test
        func `without a descriptor for the event actor nothing is started`() async {
            await #expect(processExitsWith: .success) {
                try Self.allow(3)
                await #expect(throws: Process.Error.events(.right(.platform(.posix(EMFILE))))) {
                    try await Process.Spawn.output(of: .init(executable: "/bin/true"))
                }
                #expect(Self.childless)
                try Self.allow(1024)
            }
        }

        @Test
        func `a child whose streams or end the event actor no longer takes is killed and reaped`() async {
            await #expect(processExitsWith: .success) {
                try await Kernel.Event.Actor.shared().shutdown()
                let failure = Process.Error.events(.left(.shutdown))
                let sleeper = `Process.Spawn.Child Tests`.sleeper()
                let piped = `Process.Spawn.Child Tests`.sleeper(stdout: .pipe)
                await #expect(throws: failure) { try await Process.Spawn.output(of: piped) }
                #expect(Self.childless)
                await #expect(throws: failure) { try await Process.Spawn.output(of: sleeper) }
                #expect(Self.childless)
                await #expect(throws: Either<Process.Error, Never>.left(failure)) {
                    try await Process.Spawn.running(piped) { _ throws(Never) in }
                }
                #expect(Self.childless)
                let finished = try await Process.Spawn.running(sleeper, ending: .init([])) { _ throws(Never) in }
                #expect(finished.status == .signaled(signal: 9))
                #expect(Self.childless)
            }
        }
    }

#endif
