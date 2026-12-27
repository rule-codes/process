#if os(Linux)

    import ISO_9945_C_Library
    import ISO_9945_Kernel_Process
    import Testing
    @testable import Process

    @Suite
    struct `Process.Status Tests` {
        @Test(
            arguments: [
                (0, .exited(code: 0)), (7 << 8, .exited(code: 7)), (SIGKILL, .signaled(signal: SIGKILL)),
                (SIGSTOP << 8 | 0x7F, .stopped(signal: SIGSTOP)), (0xFFFF, nil),
            ] as [(Swift.Int32, Process.Status?)]
        )
        func `the number the system gives is read as an exit, a signal or a stop, and a child that goes on has no status`(
            _ number: Swift.Int32,
            _ status: Process.Status?
        ) {
            #expect(Process.Status(ISO.`9945`.Kernel.Process.Status(rawValue: number)) == status)
        }
    }

#endif
