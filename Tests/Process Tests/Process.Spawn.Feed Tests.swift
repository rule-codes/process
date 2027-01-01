#if !os(Windows)

    @_spi(Syscall) import ISO_9945
    import ISO_9945_C_Library
    import Standard_Library_Extensions_Test_Support
    import Testing

    @testable import Process
    import Process_Current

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

        @Test
        func `all bytes reach a reader, and one that is gone is no failure`() throws {
            var ends: [Int32] = [0, 0]
            try #require(unsafe pipe(&ends) == 0)
            let count = 200_000
            let feed = Process.Spawn.Feed([UInt8](repeating: 7, count: count), into: ISO.`9945`.Kernel.Descriptor(_rawValue: ends[1]))
            let thread = try feed.start()
            var chunk = [UInt8](repeating: 0, count: 65_536)
            var total = 0
            while case let got = unsafe read(ends[0], &chunk, chunk.count), got > 0 { total += got }
            try thread.join()
            #expect(total == count)
            #expect(feed.failure == nil)
            close(ends[0])

            try #require(unsafe pipe(&ends) == 0)
            close(ends[0])
            let late = Process.Spawn.Feed([1], into: ISO.`9945`.Kernel.Descriptor(_rawValue: ends[1]))
            try late.start().join()
            #expect(late.failure == nil)
        }

        #if os(Linux)
            @Test(.hang)
            func `a thread the system has no room for is a capture failure`() async {
                await #expect(processExitsWith: .success) {
                    let feed = Process.Spawn.Feed([1], into: .invalid)
                    let held = try #require(Process.Usage.current?.virtual)
                    let room = rlim_t(Swift.UInt(held) + 4 * 1_048_576)
                    var limit = rlimit(rlim_cur: room, rlim_max: room)
                    try #require(unsafe setrlimit(__rlimit_resource_t(RLIMIT_AS.rawValue), &limit) == 0)
                    #expect(throws: Process.Error.capture(.posix(EAGAIN))) { try feed.start().join() }
                }
            }

            @Test
            func `a write the system refuses is a capture failure with its code`() throws {
                #expect(try Self.failure(writingTo: "/dev/full", O_WRONLY) == .capture(.posix(ENOSPC)))
            }
        #endif
    }

#endif
