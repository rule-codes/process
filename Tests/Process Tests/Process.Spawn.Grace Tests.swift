#if !os(Windows)

    import ISO_9945_Kernel_Process
    import Testing
    @testable import Process

    extension Process.Spawn.Group {
        @Suite
        struct Test {}
    }

    extension Process.Spawn.Group.Test {
        static let deaf = "trap '' TERM; while :; do sleep 0.1; done"

        static func configuration(
            _ script: Swift.String,
            timeout: Swift.Duration? = .milliseconds(500),
            grace: Swift.Duration = .seconds(20),
            group: Process.Spawn.Group = .inherited
        ) -> Process.Spawn.Configuration {
            .init(
                executable: "/bin/sh",
                arguments: ["-c", script],
                stdout: .pipe,
                timeout: timeout,
                grace: grace,
                group: group
            )
        }

        @Test(.timeLimit(.minutes(1)))
        func `a child that cleans up on the terminate signal ends with its own exit code`() throws {
            let started = ContinuousClock.now
            let output = try Process.Spawn.run(
                Self.configuration("trap 'echo cleaned; exit 4' TERM; while :; do sleep 0.1; done")
            )
            #expect(output.status == .exited(code: 4))
            #expect(output.expired)
            #expect(Swift.String(decoding: output.stdout ?? [], as: UTF8.self) == "cleaned\n")
            #expect(ContinuousClock.now - started < .seconds(15))
        }

        @Test(.timeLimit(.minutes(1)))
        func `a child that ignores the terminate signal is killed after the grace period`() throws {
            let started = ContinuousClock.now
            let output = try Process.Spawn.run(Self.configuration(Self.deaf, grace: .seconds(1)))
            #expect(output.status == .signaled(signal: 9))
            #expect(output.expired)
            #expect(ContinuousClock.now - started >= .milliseconds(1500))
        }

        @Test(.timeLimit(.minutes(1)))
        func `no grace kills at once`() throws {
            let started = ContinuousClock.now
            let output = try Process.Spawn.run(Self.configuration("exec sleep 30", grace: .zero))
            #expect(output.status == .signaled(signal: 9))
            #expect(ContinuousClock.now - started < .seconds(15))
        }

        @Test(.timeLimit(.minutes(1)))
        func `a group of its own ends with the child, a grandchild that ignores the terminate signal included`() throws {
            let started = ContinuousClock.now
            let output = try Process.Spawn.run(
                Self.configuration("(\(Self.deaf)) & exec sleep 40", group: .own)
            )
            #expect(output.status == .signaled(signal: 15))
            #expect(ContinuousClock.now - started < .seconds(15))
        }

        @Test(.timeLimit(.minutes(1)))
        func `the group of a spawned child is its own only when asked`() throws {
            for (group, own) in [(Process.Spawn.Group.inherited, false), (.own, true)] {
                let handle = try Process.Spawn.spawn(.init(executable: "/bin/sleep", arguments: ["0.3"], group: group))
                let id = try ISO.`9945`.Kernel.Process.Group.id(of: handle.id)
                #expect((id.underlying == Int32(handle.id)) == own)
                #expect(try handle.wait() == .exited(code: 0))
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a child that ended in time is not expired, though a grandchild holds the pipe past the limit`() throws {
            let output = try Process.Spawn.run(Self.configuration("sleep 2 & exit 0"))
            #expect(output.status == .exited(code: 0))
            #expect(!output.expired)
        }
    }

#endif
