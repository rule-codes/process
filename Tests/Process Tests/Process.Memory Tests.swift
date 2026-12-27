#if os(Linux)

    @testable import Process
    @testable import Process_Current
    import Testing

    @Suite
    struct `Process.Memory Tests` {
        @Test
        func `the current process has anonymous memory`() throws {
            let memory = try #require(Process.Memory.current)
            #expect(memory.anonymous.map { $0 > Cardinal(UInt(0)) } == true)
            #expect(memory.huge != nil)
        }

        @Test
        func `the line of a minute names each figure in MiB, and an unread one as unknown`() {
            let memory = Process.Memory(anonymous: Cardinal(UInt(3 * 1_048_576)), huge: Cardinal(UInt(2 * 1_048_576)), committed: nil)
            #expect(
                Process.Watch.memory(memory)
                    == "anonymous 3 MiB, of it huge pages 2 MiB, allocator committed unknown MiB; "
            )
            #expect(Process.Watch.memory(nil).isEmpty)
        }
    }

#endif
