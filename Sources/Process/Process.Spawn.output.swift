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
#endif
