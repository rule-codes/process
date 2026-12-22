#if !os(Windows)

    import ISO_9945_Kernel_Process
    import Testing
    @testable import Process

    @Suite
    struct `Process.Spawn.Abandon Tests` {
        @Test(.timeLimit(.minutes(1)))
        func `is killed and reaped`() throws(Process.Error) {
            let configuration = Process.Spawn.Configuration(executable: "/bin/sleep", arguments: ["30"])
            var actions = try Process.Spawn._makeActions()
            let pid = try Process.Spawn._spawnWithActions(configuration, actions: &actions)

            Process.Spawn._abandon(Process.Spawn.Child(id: pid, configuration), Process.Spawn.Watchdog())

            #expect(!Process.Spawn._exited(Process.Spawn.Child(id: pid, configuration)))
            #expect(throws: (any Swift.Error).self) {
                try Kernel.Process.Wait.exit(of: pid, options: .no.hang)
            }
        }
    }

#endif
