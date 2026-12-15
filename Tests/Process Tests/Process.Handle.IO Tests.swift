#if IO && !os(Windows)

    import Testing
    import Process

    extension Process.Handle {
        @Suite
        struct IO {
            @Test(.timeLimit(.minutes(1)))
            func `the async wait returns the exit code of a child that exits later`() async throws {
                let handle = try Process.Spawn.spawn(
                    Process.Spawn.Configuration(executable: "/bin/sh", arguments: ["-c", "sleep 0.2; exit 7"])
                )
                let status = try await handle.wait()
                #expect(status == .exited(code: 7))
            }

            @Test(.timeLimit(.minutes(1)))
            func `the async wait returns at once for a child that has already exited`() async throws {
                let handle = try Process.Spawn.spawn(
                    Process.Spawn.Configuration(executable: "/bin/sh", arguments: ["-c", "exit 3"])
                )
                try await Task.sleep(for: .milliseconds(300))
                let status = try await handle.wait()
                #expect(status == .exited(code: 3))
            }
        }
    }

#endif
