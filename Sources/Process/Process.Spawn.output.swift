#if IO && !os(Windows)
    internal import Kernel
    internal import Kernel_Event
    internal import Thread_Event

    extension Process.Spawn {

        public static func output(
            of configuration: Configuration,
            clock: some Swift.Clock<Swift.Duration> = ContinuousClock()
        ) async throws(Process.Error) -> Process.Output {
            guard !Task.isCancelled else { throw .cancelled }
            let events = try _events()

            var wiring = try Wiring(configuration, collecting: true)
            var actions = try _makeActions()
            try wiring.wire(into: &actions)
            try _addChdir(&actions, cwd: configuration.directory)

            let child = Child(id: try _spawnWithActions(configuration, actions: &actions), configuration)
            wiring.release()

            var fed: (feed: Feed, done: AsyncStream<Swift.Void>)?
            let captured: (stdout: Kernel.Event.Registration?, stderr: Kernel.Event.Registration?)
            do throws(Process.Error) {
                if let bytes = wiring.bytes {
                    let feed = Feed(bytes, into: wiring.takeFeed())
                    let (done, ended) = AsyncStream.makeStream(of: Swift.Void.self)
                    let thread = try feed.start { ended.finish() }
                    do throws(ISO.`9945`.Kernel.Thread.Error) {
                        try thread.detach()
                    } catch {

                    }
                    fed = (feed, done)
                }
                captured = (
                    try await _reading(wiring.takeStdout(), on: events),
                    try await _reading(wiring.takeStderr(), on: events)
                )
            } catch {
                _abandon(child, Watchdog())
                throw error
            }
            return try await child.output(
                stdout: captured.stdout,
                stderr: captured.stderr,
                fed: fed,
                timeout: configuration.timeout,
                limit: configuration.limit.map { Swift.Int(clamping: $0) },
                on: events,
                clock: clock
            )
        }

        internal static func _events() throws(Process.Error) -> Kernel.Event.Actor {
            do throws(Kernel.Event.Failure) {
                return try Kernel.Event.Actor.shared()
            } catch {
                throw .events(error)
            }
        }

        private static func _reading(
            _ read: consuming ISO.`9945`.Kernel.Descriptor,
            on events: Kernel.Event.Actor
        ) async throws(Process.Error) -> Kernel.Event.Registration? {
            guard read.isValid else { return nil }
            do throws(Kernel.Event.Failure) {
                return try await events.register(read, for: .read)
            } catch {
                throw .events(error)
            }
        }
    }
#endif

#if IO && os(Windows)
    internal import Byte
    internal import Synchronization
    internal import Thread_Completion_Stream
    internal import Windows_Kernel_File
    internal import Windows_Kernel_Process

    extension Process.Spawn {

        public static func output(
            of configuration: Configuration,
            clock: some Swift.Clock<Swift.Duration> = ContinuousClock()
        ) async throws(Process.Error) -> Process.Output {
            guard !Task.isCancelled else { throw .cancelled }
            guard !configuration.windows.suspended else { throw .platformUnsupported }
            let completion = try _completion()

            var wiring = try Wiring(configuration, collecting: true, overlapped: true)
            var actions = try _makeActions()
            try wiring.wire(into: &actions)
            let job = try _makeJob(configuration)
            let result = try _spawnWithActions(configuration, actions: actions, job: job)
            wiring.release()
            let child = Child(
                control: Process.Child.Control(
                    Process.Handle(processInfo: consume result, job: consume job),
                    group: configuration.group
                ),
                grace: configuration.grace
            )

            var fed: Once<Microsoft.Windows32.Kernel.Descriptor.Writer>?
            var stdout: Once<Microsoft.Windows32.Kernel.Descriptor.Reader>?
            var stderr: Once<Microsoft.Windows32.Kernel.Descriptor.Reader>?
            do throws(Process.Error) {
                do throws(Kernel.Completion.Failure) {
                    if let end = wiring.input.take() {
                        fed = Once(try await Microsoft.Windows32.Kernel.Descriptor.Writer(pipe: end, on: completion))
                    }
                    if let end = wiring.stdout.take() {
                        stdout = Once(try await Microsoft.Windows32.Kernel.Descriptor.Reader(pipe: end, on: completion))
                    }
                    if let end = wiring.stderr.take() {
                        stderr = Once(try await Microsoft.Windows32.Kernel.Descriptor.Reader(pipe: end, on: completion))
                    }
                } catch {
                    throw .completion(error)
                }
            } catch {
                child.control.kill()
                throw error
            }
            return try await child.output(
                stdout: stdout,
                stderr: stderr,
                fed: fed,
                bytes: wiring.bytes ?? [],
                timeout: configuration.timeout,
                limit: configuration.limit.map { Swift.Int(clamping: $0) },
                clock: clock
            )
        }
    }

    extension Process.Spawn.Child {
        internal func output(
            stdout: Process.Spawn.Once<Microsoft.Windows32.Kernel.Descriptor.Reader>?,
            stderr: Process.Spawn.Once<Microsoft.Windows32.Kernel.Descriptor.Reader>?,
            fed: Process.Spawn.Once<Microsoft.Windows32.Kernel.Descriptor.Writer>?,
            bytes: [UInt8],
            timeout: Swift.Duration?,
            limit: Swift.Int?,
            clock: some Swift.Clock<Swift.Duration>
        ) async throws(Process.Error) -> Process.Output {
            let (cancellation, signal) = AsyncStream.makeStream(of: Void.self)
            let supervision = Task {
                await supervise(
                    stdout: stdout,
                    stderr: stderr,
                    fed: fed,
                    bytes: bytes,
                    timeout: timeout,
                    limit: limit,
                    clock: clock,
                    until: cancellation
                )
            }
            let ending = await withTaskCancellationHandler {
                await supervision.value
            } onCancel: {
                signal.finish()
            }
            let status = try control.reap()
            if let failure = ending.failure { throw failure }
            return Process.Output(
                status: ending.expired ? .signaled(signal: 9) : status,
                stdout: ending.stdout,
                stderr: ending.stderr,
                expired: ending.expired,
                overflowed: ending.overflowed
            )
        }

        private func supervise(
            stdout: Process.Spawn.Once<Microsoft.Windows32.Kernel.Descriptor.Reader>?,
            stderr: Process.Spawn.Once<Microsoft.Windows32.Kernel.Descriptor.Reader>?,
            fed: Process.Spawn.Once<Microsoft.Windows32.Kernel.Descriptor.Writer>?,
            bytes: [UInt8],
            timeout: Swift.Duration?,
            limit: Swift.Int?,
            clock: some Swift.Clock<Swift.Duration>,
            until cancellation: AsyncStream<Void>
        ) async -> Ending {
            await withTaskGroup(of: Event.self) { group in
                group.addTask { await exit() }
                group.addTask {
                    for await _ in cancellation {}
                    return .cancelled
                }
                if let timeout { group.addTask { await Self.pause(timeout, on: clock, then: .limit) } }
                if let stdout { group.addTask { .drained(.stdout, await Self.drain(stdout, limit: limit)) } }
                if let stderr { group.addTask { .drained(.stderr, await Self.drain(stderr, limit: limit)) } }
                if let fed { group.addTask { .fed(await Self.feed(fed, bytes: bytes)) } }

                var ending = Ending(
                    draining: (stdout == nil ? 0 : 1) + (stderr == nil ? 0 : 1) + (fed == nil ? 0 : 1)
                )
                var leaving = false
                while !ending.complete, let event = await group.next() {
                    if case .drained(let stream, .success(let drained)) = event, drained.overflowed,
                        let source = stream == .stdout ? stdout : stderr
                    {
                        group.addTask { await Self.discard(source) }
                    }
                    switch ending.take(event) {
                    case .none: break
                    case .kill: control.kill()

                    case .terminate where grace > .zero && control.end(.interrupt):
                        group.addTask { await Self.pause(grace, on: clock, then: .overdue) }

                    case .terminate: control.kill()

                    case .leave: group.cancelAll()
                    }
                    if ending.lingering, !leaving {
                        leaving = true
                        group.addTask { await Self.pause(.milliseconds(200), on: clock, then: .settled) }
                    }
                }
                group.cancelAll()
                return ending
            }
        }

        private func exit() async -> Event {
            do throws(Process.Error) {
                try await control.exited()
                return .exited(nil)
            } catch {
                return .exited(error)
            }
        }

        private static func pause(
            _ duration: Swift.Duration,
            on clock: some Swift.Clock<Swift.Duration>,
            then event: Event
        ) async -> Event {
            do {
                try await clock.sleep(for: duration)
            } catch {

            }
            return event
        }

        private static func drain(
            _ source: Process.Spawn.Once<Microsoft.Windows32.Kernel.Descriptor.Reader>,
            limit: Swift.Int?
        ) async -> Result<Drain, Process.Error> {
            guard var reader = source.take() else { return .success(Drain(bytes: [])) }
            var buffer: [UInt8] = []
            let chunk = UnsafeMutableBufferPointer<Byte>.allocate(capacity: 65_536)
            defer { unsafe chunk.deallocate() }
            while true {
                var output = unsafe OutputSpan(buffer: chunk, initializedCount: 0)
                let end: Void?
                do throws(Kernel.Completion.Failure) {
                    end = try await reader.read(into: &output)
                } catch {
                    _ = unsafe output.finalize(for: chunk)
                    guard Task.isCancelled else { return .failure(.completion(error)) }
                    break
                }
                let count = unsafe output.finalize(for: chunk)
                if end != nil { break }
                let room = limit.map { Swift.max($0 - buffer.count, 0) } ?? count
                for index in 0..<Swift.min(count, room) {
                    buffer.append(UInt8(bitPattern: unsafe chunk[index]))
                }
                if count > room {
                    source.give(reader)
                    return .success(Drain(bytes: buffer, overflowed: true))
                }
            }
            await reader.close()
            return .success(Drain(bytes: buffer))
        }

        private static func discard(
            _ source: Process.Spawn.Once<Microsoft.Windows32.Kernel.Descriptor.Reader>
        ) async -> Event {
            guard var reader = source.take() else { return .discarded }
            let chunk = UnsafeMutableBufferPointer<Byte>.allocate(capacity: 65_536)
            defer { unsafe chunk.deallocate() }
            while !Task.isCancelled {
                var output = unsafe OutputSpan(buffer: chunk, initializedCount: 0)
                var ended = false
                do throws(Kernel.Completion.Failure) {
                    ended = try await reader.read(into: &output) != nil
                } catch {
                    ended = true
                }
                _ = unsafe output.finalize(for: chunk)
                if ended { break }
            }
            await reader.close()
            return .discarded
        }

        private static func feed(
            _ sink: Process.Spawn.Once<Microsoft.Windows32.Kernel.Descriptor.Writer>,
            bytes: [UInt8]
        ) async -> Process.Error? {
            guard var writer = sink.take() else { return nil }
            let given = bytes.map { Byte(bitPattern: $0) }
            do throws(Kernel.Completion.Failure) {
                try await writer.write(given.span)
            } catch {
                await writer.close()
                switch error {
                case .platform(.win32(109)), .platform(.win32(232)), .cancelled: return nil
                default: return .completion(error)
                }
            }
            await writer.close()
            return nil
        }
    }
#endif
