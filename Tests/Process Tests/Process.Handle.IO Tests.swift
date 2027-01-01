#if IO && !os(Windows)

    import Standard_Library_Extensions_Test_Support
    import Testing
    import Thread_Event_Stream
    @testable import Process

    extension Process.Handle {
        @Suite
        struct IO {
            @Test(.hang)
            func `waiting for a child that was reaped already is an error, and a signal to it is not`() throws {
                let handle = try Process.Spawn.spawn(.init(executable: "/usr/bin/true"))
                let id = handle.id
                #expect(try handle.wait() == .exited(code: 0))
                for group in [Process.Spawn.Group.inherited, .own] {
                    Process.Spawn.Child(id: id, grace: .zero, group: group).signal(.init(rawValue: 0))
                }
                #expect(throws: Process.Error.self) { try Process.Handle(id: id).wait() }
            }

            @Test(.hang)
            func `the async wait returns the exit code of a child that exits later`() async throws {
                let handle = try Process.Spawn.spawn(
                    Process.Spawn.Configuration(executable: "/bin/sh", arguments: ["-c", "sleep 0.2; exit 7"])
                )
                let status = try await handle.wait()
                #expect(status == .exited(code: 7))
            }

            @Test(.hang)
            func `the async wait returns at once for a child that has already exited`() async throws {
                let handle = try Process.Spawn.spawn(
                    Process.Spawn.Configuration(executable: "/bin/sh", arguments: ["-c", "exit 3"])
                )
                try await Process.Spawn._events().wait(exit: handle.id)
                let status = try await handle.wait()
                #expect(status == .exited(code: 3))
            }
        }
    }

#endif
