#if !os(Windows)

    @_spi(Syscall) import ISO_9945
    import ISO_9945_C_Library
    import Testing

    @testable import Process

    @Suite
    struct `Process.Spawn.Feed Tests` {

        static func failure(writingTo path: Swift.String, _ flags: Int32) throws -> Process.Error? {
            let descriptor = unsafe open(path, flags)
            try #require(descriptor >= 0)
            let feed = Process.Spawn.Feed([1], into: ISO.`9945`.Kernel.Descriptor(_rawValue: descriptor))
            let thread = try feed.start()
            try thread.join()
            return feed.failure
        }

        @Test
        func `a descriptor that takes no write is a capture failure`() throws {
            #expect(try Self.failure(writingTo: "/dev/null", O_RDONLY) == .capture(.EINVAL))
        }

        #if os(Linux)
            @Test
            func `a write the system refuses is a capture failure with its code`() throws {
                #expect(try Self.failure(writingTo: "/dev/full", O_WRONLY) == .capture(.posix(ENOSPC)))
            }
        #endif
    }

#endif
