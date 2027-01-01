#if !os(Windows)

    import ISO_9945_Kernel_Process
    import Standard_Library_Extensions_Test_Support
    import Testing
    @testable import Process

    @Suite
    struct `Process.Spawn.Abandon Tests` {
        @Test(.hang)
        func `is killed and reaped`() throws(Process.Error) {
            let configuration = Process.Spawn.Configuration(executable: "/bin/sleep", arguments: ["30"])
            var wiring = try Process.Spawn.Wiring(configuration, collecting: false)
            let child = try Process.Spawn._launch(configuration, &wiring)

            Process.Spawn._abandon(child, Process.Spawn.Watchdog())

            #expect(!Process.Spawn._exited(child.id))
            #expect(throws: (any Swift.Error).self) {
                try Kernel.Process.Wait.exit(of: child.id, options: .no.hang)
            }
        }
    }

#endif
