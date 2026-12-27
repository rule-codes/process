#if os(Linux)

    import ISO_9945_C_Library
    import Testing
    @testable import Process

    @Suite
    struct `Process.Spawn.Wiring Tests` {
        static func allowing<Failure: Swift.Error>(
            descriptors count: rlim_t,
            _ body: () throws(Failure) -> Swift.Void
        ) throws(Failure) {
            var before = rlimit()
            #expect(unsafe getrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &before) == 0)
            var limit = rlimit(rlim_cur: count, rlim_max: before.rlim_max)
            #expect(unsafe setrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &limit) == 0)
            defer { #expect(unsafe setrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &before) == 0) }
            try body()
        }

        static func error(_ body: () throws(Process.Error) -> Swift.Void) -> Process.Error? {
            do throws(Process.Error) {
                try body()
                return nil
            } catch {
                return error
            }
        }

        @Test
        func `a pipe is refused where nothing reads it, for each stream`() {
            for configuration in [
                Process.Spawn.Configuration(executable: "/bin/true", stdout: .pipe),
                Process.Spawn.Configuration(executable: "/bin/true", stderr: .pipe),
                Process.Spawn.Configuration(executable: "/bin/true", stdin: .pipe),
            ] {
                #expect(Self.error { () throws(Process.Error) in _ = try Process.Spawn.spawn(configuration).wait() } == .streamPolicyUnsupported)
            }
        }

        @Test
        func `a descriptor that cannot be copied is a capture failure`() async {
            await #expect(processExitsWith: .success) {
                let configuration = Process.Spawn.Configuration(
                    executable: "/bin/true",
                    stdout: .descriptor(.init(ISO.`9945`.Kernel.Descriptor.invalid))
                )
                let failure = Self.error { () throws(Process.Error) in
                    _ = try Process.Spawn.Wiring(configuration, collecting: false)
                }
                #expect(failure == .capture(.posix(EBADF)))
            }
        }

        @Test
        func `a descriptor past what the system hands to a child is a spawn failure`() async {
            await #expect(processExitsWith: .success) {
                let configuration = Process.Spawn.Configuration(executable: "/bin/true", stdout: .null)
                let failure = Self.error { () throws(Process.Error) in
                    let wiring = try Process.Spawn.Wiring(configuration, collecting: false)
                    var actions = try Process.Spawn._makeActions()
                    try Self.allowing(descriptors: 3) { () throws(Process.Error) in try wiring.wire(into: &actions) }
                }
                guard case .spawn = failure else {
                    Issue.record("expected a spawn failure, got \(Swift.String(describing: failure))")
                    return
                }
            }
        }
    }

#endif
