#if IO && os(Linux)

    import Clock_Concurrency
    import Either
    @_spi(Syscall) import ISO_9945
    import ISO_9945_C_Library
    import ISO_9945_Kernel_Process
    import Process_Current
    import Standard_Library_Extensions_Test_Support
    import Testing
    import Thread_Event_Stream
    import Synchronization
    @testable import Process

    @Suite(.hang)
    struct `Process.Spawn.Child Tests` {
        typealias Scarcity = `Process.Spawn.Scarcity Tests`

        static func sleeper(
            stdin: Process.Stream = .inherit,
            stdout: Process.Stream = .inherit,
            timeout: Swift.Duration? = nil,
            grace: Swift.Duration = .seconds(20)
        ) -> Process.Spawn.Configuration {
            .init(executable: "/bin/sleep", arguments: ["600"], stdin: stdin, stdout: stdout, timeout: timeout, grace: grace)
        }

        static func launch(_ configuration: Process.Spawn.Configuration) throws(Process.Error) -> Process.Spawn.Child {
            var wiring = try Process.Spawn.Wiring(configuration, collecting: false)
            return try Process.Spawn._launch(configuration, &wiring)
        }

        static func ends() throws -> (read: Int32, write: Int32) {
            var ends: [Int32] = [0, 0]
            try #require(unsafe pipe(&ends) == 0)
            return (ends[0], ends[1])
        }

        static func threadless(_ body: () async throws -> Swift.Void) async throws {
            let held = try #require(Process.Usage.current?.virtual)
            var before = rlimit()
            try #require(unsafe getrlimit(__rlimit_resource_t(RLIMIT_AS.rawValue), &before) == 0)
            var limit = rlimit(rlim_cur: rlim_t(Swift.UInt(held) + 4 * 1_048_576), rlim_max: before.rlim_max)
            try #require(unsafe setrlimit(__rlimit_resource_t(RLIMIT_AS.rawValue), &limit) == 0)
            try await body()
            try #require(unsafe setrlimit(__rlimit_resource_t(RLIMIT_AS.rawValue), &before) == 0)
        }
    }

    extension `Process.Spawn.Child Tests` {
        @Test
        func `a captured stream that takes no read ends the child with the system's code`() async throws {
            let ends = try Self.ends()
            defer { close(ends.read) }
            let child = try Self.launch(Self.sleeper())
            let events = try Process.Spawn._events()
            let registration = try await Process.Spawn._reading(ISO.`9945`.Kernel.Descriptor(_rawValue: ends.write), on: events)
            await #expect(throws: Process.Error.events(.right(.platform(.posix(EBADF))))) {
                try await child.output(stdout: registration, stderr: nil, timeout: nil, on: events, clock: Clock.Test())
            }
            #expect(kill(Int32(child.id), 0) == -1)
        }

        @Test
        func `a drained descriptor that takes no read is a capture failure`() throws {
            let ends = try Self.ends()
            close(ends.read)
            let child = try Self.launch(.init(executable: "/bin/true"))
            var wiring = try Process.Spawn.Wiring(.init(executable: "/bin/true"), collecting: true)
            wiring.stdout = ISO.`9945`.Kernel.Descriptor(_rawValue: ends.write)
            let failure = `Process.Spawn.Wiring Tests`.error { () throws(Process.Error) in
                _ = try Process.Spawn._drain(&wiring, limit: nil, child: child, Process.Spawn.Watchdog())
            }
            #expect(failure == .capture(.posix(EBADF)))
            #expect(try child.reap() == .exited(code: 0))
        }

        @Test
        func `a poll the system refuses ends a drain with its code, and a wait without an answer`() async {
            await #expect(processExitsWith: .success) {
                let ends = try Self.ends()
                let read = ISO.`9945`.Kernel.Descriptor(_rawValue: ends.read)
                let write = ISO.`9945`.Kernel.Descriptor(_rawValue: ends.write)
                var entries = [
                    ISO.`9945`.Kernel.Poll.Entry(read, requested: [.input]),
                    ISO.`9945`.Kernel.Poll.Entry(write, requested: [.input]),
                ]
                var wiring = try Process.Spawn.Wiring(.init(executable: "/bin/true"), collecting: true)
                wiring.stdout = read
                let child = try Self.launch(Self.sleeper())
                let limit = Process.Spawn.Watchdog.Limit()
                try Scarcity.allow(1)
                Process.Spawn._watchdogBody(
                    shutdown: entries[0],
                    overflowed: entries[1],
                    child: child,
                    timeout: .zero,
                    limit: limit
                )
                let expired = limit.expired.load(ordering: .acquiring)
                #expect(!expired)
                #expect(Process.Spawn._elapsed(.seconds(600), before: &entries) == nil)
                let failure = `Process.Spawn.Wiring Tests`.error { () throws(Process.Error) in
                    _ = try Process.Spawn._drain(&wiring, limit: nil, child: child, Process.Spawn.Watchdog())
                }
                #expect(failure == .capture(.posix(EINVAL)))
                try Scarcity.allow(1024)
                #expect(!Process.Spawn._exited(child.id))
                Process.Spawn._abandon(child, Process.Spawn.Watchdog())
            }
        }

        @Test
        func `a signal to a child that is gone is no failure, alone or as a group`() throws {
            for group in [Process.Spawn.Group.inherited, .own] {
                let child = try Self.launch(.init(executable: "/bin/true", group: group))
                #expect(try child.reap() == .exited(code: 0))
                child.signal(.init(rawValue: 0))
                #expect(!Process.Spawn._exited(child.id))
            }
        }

        @Test
        func `an awaited output waits for its writing thread and gives its failure`() async throws {
            let full = unsafe open("/dev/full", O_WRONLY)
            try #require(full >= 0)
            let feed = Process.Spawn.Feed([1], into: ISO.`9945`.Kernel.Descriptor(_rawValue: full))
            let (done, ended) = Process.Spawn._ending()
            let child = try Self.launch(.init(executable: "/bin/sleep", arguments: ["0.1"]))
            let events = try Process.Spawn._events()
            let output = Task {
                try await child.output(stdout: nil, stderr: nil, fed: (feed, done), timeout: nil, on: events, clock: Clock.Test())
            }
            try await events.wait(exit: child.id)
            try feed.start { ended.finish() }.join()
            await #expect(throws: Process.Error.capture(.posix(ENOSPC))) { try await output.value }
        }

        @Test
        func `the threads that write and that watch are given back`() async {
            await #expect(processExitsWith: .success) {
                func grown(_ body: () throws -> Swift.Void) throws -> Swift.UInt64 {
                    try body()
                    let before = try #require(Process.Usage.current?.virtual)
                    for _ in 0..<60 { try body() }
                    let after = try #require(Process.Usage.current?.virtual)
                    return Swift.UInt64(Swift.UInt(after)) &- Swift.UInt64(Swift.UInt(before))
                }
                let fed = Process.Spawn.Configuration(executable: "/bin/true", stdin: .bytes([1]))
                let timed = Process.Spawn.Configuration(executable: "/bin/true", timeout: .seconds(60))
                let stacks: Swift.UInt64 = 200 * 1_048_576
                let written = try grown { _ = try Process.Spawn.run(fed) }
                #expect(written < stacks)
                let watched = try grown { _ = try Process.Spawn.run(timed) }
                #expect(watched < stacks)
                let detached = try grown { _ = try Process.Spawn.spawn(fed).wait() }
                #expect(detached < stacks)
            }
        }

        @Test
        func `a wake byte ends a wait at its pipe, and one for a pipe that is gone ends none`() throws {
            let ends = try Self.ends()
            let read = ISO.`9945`.Kernel.Descriptor(_rawValue: ends.read)
            let write = ISO.`9945`.Kernel.Descriptor(_rawValue: ends.write)
            var entries = [ISO.`9945`.Kernel.Poll.Entry(read, requested: [.input])]
            Process.Spawn._writeWakeByte(.invalid)
            #expect(Process.Spawn._elapsed(.zero, before: &entries) == true)
            Process.Spawn._writeWakeByte(write)
            #expect(Process.Spawn._elapsed(.seconds(30), before: &entries) == false)
        }

        @Test
        func `where the system reaps every child itself, a run says that the wait failed`() async {
            await #expect(processExitsWith: .success) {
                _ = signal(SIGCHLD, SIG_IGN)
                let gone = Process.Error.wait(.wait(.posix(ECHILD)))
                let child = try Self.launch(Self.sleeper())
                Process.Spawn._abandon(child, Process.Spawn.Watchdog())
                #expect(kill(Int32(child.id), 0) == -1)
                #expect(throws: gone) {
                    try Process.Spawn.run(.init(executable: "/bin/cat", stdin: .bytes([1]), stdout: .pipe, timeout: .seconds(60)))
                }
                await #expect(throws: gone) { try await Process.Spawn.output(of: .init(executable: "/bin/true", stdout: .pipe)) }
                await #expect(throws: Either<Process.Error, Never>.left(gone)) {
                    try await Process.Spawn.running(Self.sleeper()) { _ throws(Never) in }
                }
            }
        }

        @Test
        func `a child whose thread cannot start is killed and reaped`() async {
            await #expect(processExitsWith: .success) {
                let fed = Self.sleeper(stdin: .bytes([1]))
                let timed = Self.sleeper(timeout: .seconds(600))
                let failure = Process.Error.capture(.posix(EAGAIN))
                _ = try await Process.Spawn.output(of: .init(executable: "/bin/true"))
                try await Self.threadless {
                    #expect(throws: failure) { try Process.Spawn.spawn(fed).wait() }
                    #expect(throws: failure) { try Process.Spawn.run(fed) }
                    #expect(throws: failure) { try Process.Spawn.run(timed) }
                    await #expect(throws: failure) { try await Process.Spawn.output(of: fed) }
                }
                #expect(Scarcity.childless)
            }
        }

        @Test
        func `a spawn that would need a watchdog for its limit is refused`() {
            #expect(throws: Process.Error.streamPolicyUnsupported) {
                try Process.Spawn.spawn(.init(executable: "/bin/true", limit: 1)).wait()
            }
        }

        @Test
        func `an awaited child without grace is killed at its time limit`() async throws {
            let output = try await Process.Spawn.output(of: Self.sleeper(timeout: .milliseconds(1), grace: .zero))
            #expect(output.status == .signaled(signal: 9))
            #expect(output.expired)
        }

        @Test
        func `a session of its own needs no group of its own, for another user too`() throws {
            for identity in [nil, ISO.`9945`.Kernel.Process.Spawn.Identity(user: .init(_unchecked: geteuid()))] {
                var configuration = Self.sleeper()
                configuration.session = true
                configuration.group = .own
                configuration.identity = identity
                let child = try Self.launch(configuration)
                let id = Int32(child.id)
                #expect(getsid(id) == id)
                #expect(getpgid(id) == id)
                child.signal(.kill)
                #expect(try child.reap() == .signaled(signal: 9))
            }
        }

        @Test
        func `a scope whose task is cancelled gives no value, before the start and after the body`() async {
            let cancelled = Either<Process.Error, Never>.left(.cancelled)
            await Task {
                unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
                _ = await #expect(throws: cancelled) {
                    try await Process.Spawn.running(Self.sleeper()) { _ throws(Never) in Issue.record("the body ran") }
                }
            }.value
            await Task {
                _ = await #expect(throws: cancelled) {
                    try await Process.Spawn.running(Self.sleeper()) { _ throws(Never) in
                        unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
                    }
                }
            }.value
        }

        @Test
        func `an environment entry that is no text is passed over`() async {
            await #expect(processExitsWith: .success) {
                #expect(unsafe putenv(strdup("PROCESS_TEST_BYTES=\u{41}")) == 0)
                let entry = unsafe strdup("PROCESS_TEST_TEXT=?")!
                unsafe entry[18] = CChar(bitPattern: 0xFF)
                #expect(unsafe putenv(entry) == 0)
                #expect(Process.Spawn.Executable._environmentValue("PROCESS_TEST_TEXT") == nil)
                #expect(Process.Spawn.Executable._environmentValue("PROCESS_TEST_BYTES") == "A")
            }
        }
    }

#endif
