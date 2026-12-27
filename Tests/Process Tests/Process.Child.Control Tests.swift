#if IO && !os(Windows)

    import ISO_9945_C_Library
    import ISO_9945_Kernel_Process
    import Testing
    @testable import Process

    @Suite
    struct `Process.Child.Control Tests` {
        @Test
        func `a signal the system does not know is an error, for the child and for its group`() async throws {
            let configuration = Process.Spawn.Configuration(executable: "/bin/sleep", arguments: ["60"], group: .own)
            let finished = try await Process.Spawn.running(configuration) { child throws in
                #expect(throws: Process.Error.capture(.posix(EINVAL))) { try child.control.signal(group: .init(rawValue: 1000)) }
                let error = try #require(throws: Process.Error.self) { try child.control.signal(.init(rawValue: 1000)) }
                guard case .spawn = error else {
                    Issue.record("expected the error of a refused signal, got \(error)")
                    return
                }
            }
            #expect(finished.status == .signaled(signal: SIGTERM))
        }

        @Test
        func `nothing is sent to a group the child does not lead, or once the child is reaped`() async throws {
            let finished = try await Process.Spawn.running(.init(executable: "/bin/sleep", arguments: ["60"])) { child throws in
                #expect(try !child.control.signal(group: .init(rawValue: 0)))
                return child.control
            }
            finished.value.end(.kill)
            #expect(try !finished.value.signal(.init(rawValue: 0)))
        }
    }

#endif
