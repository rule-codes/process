#if os(Linux)

    @testable import Process
    @testable import Process_Current
    import Synchronization
    import Testing
    import Thread

    @Suite(.serialized, .timeLimit(.minutes(1)))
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
        func `a step that grows memory is reported`() async {
            let lines = Lines()
            let held = await Process.Watch.measuring("growing", writing: lines.write) { Self.touch(mebibytes: 128) }
            #expect(held.last == 1)
            #expect(lines.all.count == 1)
            #expect(lines.all.first?.hasPrefix("memory: growing took ") == true)
        }

        @Test
        func `a step that does not grow memory is not reported`() async {
            #expect(Self.touch(mebibytes: 256).last == 1)
            let lines = Lines()
            let answer = await Process.Watch.measuring("quiet", writing: lines.write) { 1 }
            #expect(answer == 1)
            #expect(lines.all == [])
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
            let lines = Lines()
            let watch = Process.Watch(writing: lines.write)
            let held = await watch.answering("GET /large") { Self.touch(mebibytes: 512) }
            #expect(held.last == 1)
            #expect(lines.all.first?.hasSuffix("while answering GET /large") == true)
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
            watch.start(on: executor, every: .seconds(1), within: .seconds(120))
            #expect(warned.wait(timeout: .seconds(30)))
            watch.stop()
            blocked.open()
            executor.shutdown()
            #expect(lines.all.first?.hasPrefix("watch: the executor is ") == true)
        }

        @Test
        func `a warning that ends after the stop starts no new watch`() throws {
            let executor = Thread.Executor()
            let watch = Process.Watch(writing: { _ in })
            watch.start(on: executor, every: .seconds(60))
            let running = try #require(watch.watch.withLock { $0 })
            watch.stop()
            watch.warn(executor, while: running)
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
                await watch.report(every: .seconds(60), clock: ContinuousClock(), adding: { "nothing lost" })
            }
            for await _ in written { break }
            report.cancel()
            await report.value
            #expect(lines.all.first?.hasPrefix("process: resident ") == true)
            #expect(lines.all.first?.hasSuffix("; nothing lost") == true)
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
                await watch.report(every: .seconds(60), clock: ContinuousClock())
            }
            for await _ in written { break }
            report.cancel()
            await report.value
            #expect(lines.all.first?.hasPrefix("process: resident ") == true)
            #expect(lines.all.first?.contains("pressure") == true)
        }
    }

#endif
