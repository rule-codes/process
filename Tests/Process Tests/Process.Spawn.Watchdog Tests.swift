#if !os(Windows)

    import Standard_Library_Extensions_Test_Support
    import Testing
    @testable import Process
    #if IO
        import Clock_Concurrency
    #endif

    @Suite(.hang)
    struct `Process.Spawn.Watchdog Tests` {
        static let endless: [Swift.Duration] = [.seconds(Swift.Int64.max), .seconds(Swift.Int64.max) * 4]

        @Test(arguments: endless)
        func `a time limit longer than the system can count never expires`(_ timeout: Swift.Duration) throws {
            let output = try Process.Spawn.run(.init(executable: "/bin/echo", arguments: ["a"], stdout: .pipe, timeout: timeout))
            #expect(output.status == .exited(code: 0))
            #expect(!output.expired)
        }

        @Test
        func `a watchdog that was not armed has nothing to wake or to end`() {
            let watchdog = Process.Spawn.Watchdog()
            watchdog.overflow()
            let expired = Process.Spawn._disarmWatchdog(watchdog)
            #expect(!expired)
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

            struct Stepped: Swift.Clock {
                let clock = Clock.Test()
                let steps: AsyncStream<Swift.Duration>.Continuation

                var now: Clock.Test.Instant { clock.now }

                var minimumResolution: Swift.Duration { .zero }

                func sleep(until deadline: Clock.Test.Instant, tolerance: Swift.Duration?) async throws {
                    let step = now.duration(to: deadline)
                    steps.yield(step)
                    await clock.advance(by: step)
                }
            }

            @Test
            func `a long pause is slept in steps that add up to it`() async {
                let (steps, step) = AsyncStream.makeStream(of: Swift.Duration.self)
                let longest = Swift.Duration.seconds(Swift.Int32.max)
                await Process.Spawn._pause(longest * 2 + .seconds(5), on: Stepped(steps: step))
                await Process.Spawn._pause(.zero, on: Stepped(steps: step))
                await Process.Spawn._pause(.zero - longest, on: Stepped(steps: step))
                step.finish()
                #expect(await steps.reduce(into: []) { $0.append($1) } == [longest, longest, .seconds(5), .zero, .zero])
            }
        #endif
    }

#endif
