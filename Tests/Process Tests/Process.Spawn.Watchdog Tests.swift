#if !os(Windows)

    import Testing
    @testable import Process
    #if IO
        import Clock_Concurrency
    #endif

    @Suite(.timeLimit(.minutes(1)))
    struct `Process.Spawn.Watchdog Tests` {
        static let endless: [Swift.Duration] = [.seconds(Swift.Int64.max), .seconds(Swift.Int64.max) * 4]

        @Test(arguments: endless)
        func `a time limit longer than the system can count never expires`(_ timeout: Swift.Duration) throws {
            let output = try Process.Spawn.run(.init(executable: "/bin/echo", arguments: ["a"], stdout: .pipe, timeout: timeout))
            #expect(output.status == .exited(code: 0))
            #expect(!output.expired)
        }

        @Test
        func `the milliseconds of a wait are rounded up and held within what poll takes`() {
            func milliseconds(_ duration: Swift.Duration) -> Swift.Int32 {
                Process.Spawn._durationToPollMilliseconds(duration)
            }
            #expect(milliseconds(.zero) == 0)
            #expect(milliseconds(.seconds(-1)) == 0)
            #expect(milliseconds(.nanoseconds(1)) == 1)
            #expect(milliseconds(.milliseconds(1)) == 1)
            #expect(milliseconds(.milliseconds(1) + .nanoseconds(1)) == 2)
            #expect(milliseconds(.seconds(3)) == 3000)
            #expect(milliseconds(.milliseconds(Swift.Int32.max - 1)) == Swift.Int32.max - 1)
            #expect(milliseconds(.milliseconds(Swift.Int32.max) - .nanoseconds(1)) == Swift.Int32.max)
            #expect(milliseconds(.milliseconds(Swift.Int32.max)) == Swift.Int32.max)
            #expect(milliseconds(.seconds(Swift.Int64.max) * 4) == Swift.Int32.max)
        }

        #if IO
            @Test(arguments: endless)
            func `a time limit longer than the clock can sleep never expires`(_ timeout: Swift.Duration) async throws {
                let configuration = Process.Spawn.Configuration(executable: "/bin/echo", arguments: ["a"], stdout: .pipe, timeout: timeout)
                let output = try await Process.Spawn.output(of: configuration)
                #expect(output.status == .exited(code: 0))
                #expect(!output.expired)
            }
        #endif
    }

#endif
