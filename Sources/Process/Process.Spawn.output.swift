#if IO && !os(Windows)
    internal import Kernel
    internal import Kernel_Event
    internal import Thread_Event

    extension Process.Spawn {

        public static func output(
            of configuration: Configuration,
            clock: some Swift.Clock<Swift.Duration> = ContinuousClock()
        ) async throws(Process.Error) -> Process.Output {
            guard configuration.stdin == .inherit else { throw .streamPolicyUnsupported }
            guard !Task.isCancelled else { throw .cancelled }
            let events = try _events()

            var actions = try _makeActions()
            let stdout = configuration.stdout == .pipe ? try _makePipe() : nil
            let stderr = configuration.stderr == .pipe ? try _makePipe() : nil
            try _wire(stdout, to: .stdout, in: &actions)
            try _wire(stderr, to: .stderr, in: &actions)
            try _addChdir(&actions, cwd: configuration.directory)

            let child = Child(id: try _spawnWithActions(configuration, actions: &actions), configuration)
            let captured: (stdout: Kernel.Event.Registration?, stderr: Kernel.Event.Registration?)
            do throws(Process.Error) {
                captured = (try await _reading(stdout, on: events), try await _reading(stderr, on: events))
            } catch {
                _abandon(child, Watchdog())
                throw error
            }
            return try await child.output(
                stdout: captured.stdout,
                stderr: captured.stderr,
                timeout: configuration.timeout,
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

        private static func _wire(
            _ pipe: borrowing ISO.`9945`.Kernel.Pipe.Descriptors?,
            to target: ISO.`9945`.Kernel.Process.Spawn.Actions.Target,
            in actions: inout ISO.`9945`.Kernel.Process.Spawn.Actions
        ) throws(Process.Error) {
            switch pipe {
            case nil: return

            case .some(let pipe):
                do throws(ISO.`9945`.Kernel.Process.Error) {
                    try actions.add(dup2: pipe.write, to: target)
                    try actions.add(close: .init(pipe.read))
                } catch {
                    throw .spawn(error)
                }
            }
        }

        private static func _reading(
            _ pipe: consuming ISO.`9945`.Kernel.Pipe.Descriptors?,
            on events: Kernel.Event.Actor
        ) async throws(Process.Error) -> Kernel.Event.Registration? {
            guard let pipe = consume pipe else { return nil }
            let read = try _closeWriteEnd(pipe)
            do throws(Kernel.Event.Failure) {
                return try await events.register(read, for: .read)
            } catch {
                throw .events(error)
            }
        }
    }
#endif
