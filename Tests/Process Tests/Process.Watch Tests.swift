#if os(Linux)

    @testable import Process
    @testable import Process_Current
    import Clock_Concurrency
    import Synchronization
    import Standard_Library_Extensions_Test_Support
    import Testing
    import Thread

    @Suite(.hang)
    struct `Process.Watch Tests` {
        final class Lines: Sendable {
            // SAFETY: a lock, because the watch thread writes lines while no executor runs tasks.
            let written = Mutex<[Swift.String]>([])
            let ended = Thread.Gate()

            var all: [Swift.String] { written.withLock { $0 } }

            func write(_ line: Swift.String) {
                written.withLock { $0.append(line) }
            }
        }

        static func touch(mebibytes: Swift.Int) -> [Swift.UInt8] {
            [Swift.UInt8](repeating: 1, count: mebibytes * 1_048_576)
        }

        @Test
        func `what is not known is said`() {
            typealias Watch = Process.Watch
            #expect(Watch.usage(nil) == "what the process holds is not known on this platform")
            #expect(Watch.pressure(nil) == "pressure is not known on this platform")
            let share = Process.Pressure.Share(some: 1.5, full: 0.5)
            let pressure = Process.Pressure(memory: share, processor: .init(some: 2, full: nil), io: nil)
            #expect(Watch.pressure(pressure) == "memory pressure 1.5% some, 0.5% full, cpu pressure 2.0% some, no full, io pressure unknown")
        }

        @Test
        func `memory is read in whole mebibytes`() {
            var usage = Self.usage(resident: 3_145_727, peak: nil)
            #expect(Process.Watch.usage(usage) == "resident 2 MiB, at most unknown MiB, unknown threads, unknown open descriptors")
            usage.threads = 4
            usage.descriptors = 5
            #expect(Process.Watch.usage(usage).hasSuffix("4 threads, 5 open descriptors"))
        }

        static func usage(resident: Cardinal?, peak: Cardinal?) -> Process.Usage {
            var usage = Process.Usage.children!
            usage.resident = resident
            usage.peak = peak
            return usage
        }

        @Test
        func `memory grew from twenty mebibytes on, and never where a reading lacks`() {
            let grown = Cardinal(Process.Watch.grown)
            func grew(_ before: Cardinal?, _ after: Cardinal?) -> Swift.Bool {
                Process.Watch.grew(from: Self.usage(resident: before, peak: nil), to: Self.usage(resident: after, peak: nil))
            }
            #expect(grew(7, Cardinal(Process.Watch.grown + 7)))
            #expect(!grew(8, Cardinal(Process.Watch.grown + 7)))
            #expect(!grew(grown, .zero))
            #expect(!grew(Cardinal(Swift.UInt.max), Cardinal(Swift.UInt.max)))
            #expect(!grew(nil, grown) && !grew(.zero, nil))
        }

        @Test
        func `the peak was raised only by a higher one`() {
            func raised(_ before: Cardinal?, _ after: Cardinal?) -> Swift.Bool {
                Process.Watch.raised(from: Self.usage(resident: nil, peak: before), to: Self.usage(resident: nil, peak: after))
            }
            #expect(raised(1, 2))
            #expect(!raised(2, 2))
            #expect(!raised(nil, 2) && !raised(2, nil))
        }

        @Test
        func `a stall names the last five of the lines noted`() {
            let lines = Lines()
            let watch = Process.Watch(writing: lines.write, ending: { lines.ended.open() })
            for number in 1...Process.Watch.kept + 3 { watch.note("line \(number)") }
            #expect(watch.recent.withLock { $0.count } == Process.Watch.kept)
            #expect(watch.recent.withLock { $0.first } == "line 4")
            watch.stalled(after: .seconds(1))
            #expect(lines.all.first?.contains("answered last: line 19 | line 20 | line 21 | line 22 | line 23; still answering: ") == true)
            #expect(lines.ended.isOpen)
        }

        @Test
        func `a process that can open nothing still tells its times`() async {
            await #expect(processExitsWith: .success) {
                var usage: Process.Usage?
                var pressure: Process.Pressure? = .init(memory: nil, processor: nil, io: nil)
                `Process.Spawn.Wiring Tests`.allowing(descriptors: 0) {
                    usage = Process.Usage.current
                    pressure = Process.Pressure.current
                }
                let held = try #require(usage)
                #expect(held.resident == nil && held.threads == nil && held.descriptors == nil)
                #expect(held.peak != nil)
                #expect(held.total.storage == nil && held.total.calls == nil)
                #expect(pressure == nil)
            }
        }

        @Test
        func `a step that grows memory is reported`() async {
            await #expect(processExitsWith: .success) {
                let lines = `Process.Watch Tests`.Lines()
                let held = await Process.Watch.measuring("growing", writing: lines.write) {
                    `Process.Watch Tests`.touch(mebibytes: 128)
                }
                #expect(held.last == 1)
                #expect(lines.all.count == 1)
                #expect(lines.all.first?.hasPrefix("memory: growing took ") == true)
            }
        }

        @Test
        func `a step that does not grow memory is not reported`() async {
            await #expect(processExitsWith: .success) {
                #expect(`Process.Watch Tests`.touch(mebibytes: 256).last == 1)
                let lines = `Process.Watch Tests`.Lines()
                let answer = await Process.Watch.measuring("quiet", writing: lines.write) { 1 }
                #expect(answer == 1)
                #expect(lines.all == [])
            }
        }

        @Test
        func `a blocked executor is seen within the limit and the process is ended`() {
            let executor = Thread.Executor()
            let blocked = Thread.Gate()
            let lines = Lines()
            let watch = Process.Watch(writing: lines.write, ending: { lines.ended.open() })
            watch.note("GET /noted")
            Task(executorPreference: executor) { blocked.wait() }
            watch.start(on: executor, every: .milliseconds(10), within: .milliseconds(50))
            #expect(lines.ended.wait(timeout: .seconds(10)))
            #expect(lines.all.first?.hasPrefix("watch: the executor ran no task for ") == true)
            #expect(lines.all.first?.contains("answered last: GET /noted") == true)
            watch.stop()
            blocked.open()
            executor.shutdown()
        }

        @Test
        func `an answer that grows memory is reported with its line`() async {
            await #expect(processExitsWith: .success) {
                let lines = `Process.Watch Tests`.Lines()
                let watch = Process.Watch(writing: lines.write)
                let held = await watch.answering("GET /large") { `Process.Watch Tests`.touch(mebibytes: 512) }
                #expect(held.last == 1)
                #expect(lines.all.first?.hasSuffix("while answering GET /large") == true)
            }
        }

        @Test
        func `a stall lists what is still answered, the oldest first`() async {
            let executor = Thread.Executor()
            let blocked = Thread.Gate()
            let lines = Lines()
            let watch = Process.Watch(writing: lines.write, ending: { lines.ended.open() })
            let (started, start) = AsyncStream.makeStream(of: Void.self)
            let (finished, finish) = AsyncStream.makeStream(of: Void.self)
            var waiting = started.makeAsyncIterator()
            let first = Task {
                await watch.answering("GET /first") {
                    start.yield()
                    for await _ in finished {}
                }
            }
            await waiting.next()
            let (released, release) = AsyncStream.makeStream(of: Void.self)
            let second = Task {
                await watch.answering("GET /second") {
                    start.yield()
                    for await _ in released {}
                }
            }
            await waiting.next()
            Task(executorPreference: executor) { blocked.wait() }
            watch.start(on: executor, every: .milliseconds(10), within: .milliseconds(50))
            #expect(lines.ended.wait(timeout: .seconds(10)))
            watch.stop()
            blocked.open()
            executor.shutdown()
            finish.finish()
            release.finish()
            await first.value
            await second.value
            let open = lines.all.first?.split(separator: "still answering: ").last?.split(separator: " | ") ?? []
            #expect(open.map { $0.split(separator: " for ").first } == ["GET /first", "GET /second"])
        }

        @Test
        func `a watch of the global executor does not end a process that answers`() {
            let lines = Lines()
            let watch = Process.Watch(writing: lines.write, ending: { lines.ended.open() })
            watch.start(every: .milliseconds(10), within: .seconds(60))
            #expect(!lines.ended.wait(timeout: .milliseconds(100)))
            watch.stop()
            #expect(lines.all == [])
        }

        @Test
        func `a stall of the global executor ends the process with code 70`() async {
            await #expect(processExitsWith: .exitCode(70)) {
                let watch = Process.Watch(writing: { _ in })
                let blocked = Thread.Gate()
                watch.start(every: .milliseconds(10), within: .milliseconds(50))
                for _ in 0..<1_024 {
                    Task.detached { blocked.wait() }
                }
                blocked.wait()
            }
        }

        @Test
        func `an executor that is late is reported before the limit`() {
            let executor = Thread.Executor()
            let blocked = Thread.Gate()
            let warned = Thread.Gate()
            let lines = Lines()
            let watch = Process.Watch(writing: { line in
                lines.write(line)
                warned.open()
            })
            Task(executorPreference: executor) { blocked.wait() }
            watch.start(on: executor, every: .seconds(1), within: .seconds(120), late: .milliseconds(50))
            #expect(warned.wait(timeout: .seconds(30)))
            watch.stop()
            blocked.open()
            executor.shutdown()
            #expect(lines.all.first?.hasPrefix("watch: the executor is ") == true)
        }

        @Test
        func `a limit and an interval past what the system can count end nothing`() {
            let executor = Thread.Executor()
            let lines = Lines()
            let watch = Process.Watch(writing: lines.write, ending: { lines.ended.open() })
            let longest = Swift.Duration.seconds(Swift.Int64.max) * 4
            watch.start(on: executor, every: longest, within: longest)
            #expect(!lines.ended.wait(timeout: .milliseconds(100)))
            watch.stop()
            #expect(lines.all == [])
            executor.shutdown()
        }

        @Test
        func `an executor that stays late is reported again`() {
            let executor = Thread.Executor()
            let blocked = Thread.Gate()
            let warned = Thread.Gate()
            let lines = Lines()
            let watch = Process.Watch(writing: { line in
                lines.write(line)
                if lines.all.count == 2 { warned.open() }
            })
            Task(executorPreference: executor) { blocked.wait() }
            watch.start(on: executor, every: .seconds(1), within: .seconds(120), late: .milliseconds(20))
            #expect(warned.wait(timeout: .seconds(30)))
            watch.stop()
            blocked.open()
            executor.shutdown()
        }

        @Test(arguments: [(Swift.Duration.milliseconds(50), Swift.Duration.seconds(60)), (.seconds(60), .milliseconds(50))])
        func `a watch that was stopped reports nothing, though something still holds it`(
            _ limit: Swift.Duration,
            _ late: Swift.Duration
        ) throws {
            let executor = Thread.Executor()
            let blocked = Thread.Gate()
            let lines = Lines()
            let written = Thread.Gate()
            let watch = Process.Watch(
                writing: { line in
                    lines.write(line)
                    written.open()
                },
                ending: {}
            )
            watch.start(on: executor, every: .milliseconds(10), within: limit, late: late)
            let held = (watch.watch.withLock { $0 }, watch.early.withLock { $0 })
            watch.stop()
            Task(executorPreference: executor) { blocked.wait() }
            #expect(!written.wait(timeout: .milliseconds(1500)))
            #expect(lines.all == [])
            blocked.open()
            executor.shutdown()
            withExtendedLifetime(held) {}
        }

        @Test
        func `a step is slow from the lateness on`() {
            #expect(Process.Watch.slow(Process.Watch.late))
            #expect(!Process.Watch.slow(Process.Watch.late - .nanoseconds(1)))
        }

        @Test
        func `a change of memory is told from one reading to the next`() {
            let mebibyte: Swift.UInt = 1_048_576
            let before = Self.usage(resident: Cardinal(mebibyte), peak: Cardinal(2 * mebibyte))
            let after = Self.usage(resident: Cardinal(3 * mebibyte), peak: nil)
            #expect(Process.Watch.change(from: before, to: after) == "resident 1 to 3 MiB, at most 2 to unknown MiB")
        }

        @Test
        func `a warning that ends after the stop starts no new watch`() throws {
            let executor = Thread.Executor()
            let watch = Process.Watch(writing: { _ in })
            watch.start(on: executor, every: .seconds(60))
            let running = try #require(watch.watch.withLock { $0 })
            watch.stop()
            watch.warn(executor, while: running, after: .zero)
            #expect(watch.early.withLock { $0 == nil })
            executor.shutdown()
        }

        @Test
        func `the report writes what the process holds and what is added to it`() async {
            let lines = Lines()
            let (written, signal) = AsyncStream.makeStream(of: Void.self)
            let watch = Process.Watch(writing: { line in
                lines.write(line)
                signal.yield()
            })
            let report = Task {
                await watch.report(every: .seconds(60), clock: Clock.Test(), adding: { "nothing lost" })
            }
            for await _ in written { break }
            report.cancel()
            await report.value
            #expect(lines.all.first?.hasPrefix("process: resident ") == true)
            #expect(lines.all.first?.hasSuffix("; nothing lost") == true)
        }

        struct Ending: Swift.Clock {
            let clock = Clock.Test()

            var now: Clock.Test.Instant { clock.now }

            var minimumResolution: Swift.Duration { .zero }

            func sleep(until deadline: Clock.Test.Instant, tolerance: Swift.Duration?) async throws {
                unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
            }
        }

        @Test
        func `the report ends once its task was cancelled, though the clock slept to its end`() async {
            let lines = Lines()
            let watch = Process.Watch(writing: lines.write)
            await Task { await watch.report(every: .seconds(60), clock: Ending()) }.value
            #expect(lines.all.count == 1)
        }

        @Test
        func `a report to which nothing is added ends with the pressure`() async {
            let lines = Lines()
            let (written, signal) = AsyncStream.makeStream(of: Void.self)
            let watch = Process.Watch(writing: { line in
                lines.write(line)
                signal.yield()
            })
            let report = Task {
                await watch.report(every: .seconds(60), clock: Clock.Test())
            }
            for await _ in written { break }
            report.cancel()
            await report.value
            #expect(lines.all.first?.hasPrefix("process: resident ") == true)
            #expect(lines.all.first?.contains("pressure") == true)
        }
    }

#endif
