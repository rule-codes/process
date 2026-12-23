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
