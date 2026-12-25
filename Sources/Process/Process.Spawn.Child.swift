#if !os(Windows)
    internal import Kernel

    extension Process.Spawn {
        internal struct Child: Sendable {
            internal let id: ISO.`9945`.Kernel.Process.ID
            internal let grace: Swift.Duration
            internal let group: Process.Spawn.Group
        }
    }

    extension Process.Spawn.Child {
        internal init(id: ISO.`9945`.Kernel.Process.ID, _ configuration: Process.Spawn.Configuration) {
            let group = configuration.session ? Process.Spawn.Group.own : configuration.group
            self.init(id: id, grace: configuration.grace, group: group)
        }

        internal func signal(_ number: ISO.`9945`.Kernel.Signal.Number) {
            switch group {
            case .inherited, .id:
                do throws(ISO.`9945`.Kernel.Process.Error) {
                    try Kernel.Process.Kill.kill(id, number)
                } catch {

                }

            case .own:
                do throws(ISO.`9945`.Kernel.Signal.Error) {
                    try Kernel.Signal.Send.to(number, group: .init(_unchecked: Int32(id)))
                } catch {

                }
            }
        }

        internal func reap() throws(Process.Error) -> Process.Status {
            try Process.Handle(self).wait()
        }
    }
#endif

#if IO && !os(Windows)
    internal import Kernel
    internal import Kernel_Event
    internal import Thread_Event

    extension Process.Spawn.Child {
        internal func output(
            stdout: Kernel.Event.Registration?,
            stderr: Kernel.Event.Registration?,
            fed: (feed: Process.Spawn.Feed, done: AsyncStream<Swift.Void>)? = nil,
            timeout: Swift.Duration?,
            limit: Swift.Int? = nil,
            on events: Kernel.Event.Actor,
            clock: some Swift.Clock<Swift.Duration>
        ) async throws(Process.Error) -> Process.Output {
            let (cancellation, signal) = AsyncStream.makeStream(of: Void.self)
            let supervision = Task {
                await supervise(
                    stdout: stdout,
                    stderr: stderr,
                    fed: fed,
                    timeout: timeout,
                    limit: limit,
                    on: events,
                    clock: clock,
                    until: cancellation
                )
            }
            let ending = await withTaskCancellationHandler {
                await supervision.value
            } onCancel: {
                signal.finish()
            }
            let status = try reap()
            if let failure = ending.failure { throw failure }
            return Process.Output(
                status: status,
                stdout: ending.stdout,
                stderr: ending.stderr,
                expired: ending.expired,
                overflowed: ending.overflowed
            )
        }

        private func supervise(
            stdout: Kernel.Event.Registration?,
            stderr: Kernel.Event.Registration?,
            fed: (feed: Process.Spawn.Feed, done: AsyncStream<Swift.Void>)?,
            timeout: Swift.Duration?,
            limit: Swift.Int?,
            on events: Kernel.Event.Actor,
            clock: some Swift.Clock<Swift.Duration>,
            until cancellation: AsyncStream<Void>
        ) async -> Ending {
            await withTaskGroup(of: Event.self) { group in
                group.addTask { await exit(on: events) }
                group.addTask {
                    for await _ in cancellation {}
                    return .cancelled
                }
                if let timeout { group.addTask { await Self.pause(timeout, on: clock, then: .limit) } }
                if let stdout { group.addTask { .drained(.stdout, await Self.drain(stdout, limit: limit)) } }
                if let stderr { group.addTask { .drained(.stderr, await Self.drain(stderr, limit: limit)) } }
                if let fed {
                    group.addTask {
                        for await _ in fed.done {}
                        return .fed(fed.feed.failure)
                    }
                }

                var ending = Ending(
                    draining: (stdout == nil ? 0 : 1) + (stderr == nil ? 0 : 1) + (fed == nil ? 0 : 1)
                )
                var leaving = false
                while !ending.complete, let event = await group.next() {
                    if case .drained(let stream, .success(let drained)) = event, drained.overflowed,
                        let registration = stream == .stdout ? stdout : stderr
                    {
                        group.addTask { await Self.discard(registration) }
                    }
                    switch ending.take(event) {
                    case .none: break
                    case .kill: self.signal(.kill)

                    case .terminate where grace > .zero:
                        self.signal(.terminate)
                        group.addTask { await Self.pause(grace, on: clock, then: .overdue) }

                    case .terminate: self.signal(.kill)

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

        private func exit(on events: Kernel.Event.Actor) async -> Event {
            do throws(Kernel.Event.Failure) {
                try await events.wait(exit: id)
                return .exited(nil)
            } catch {
                return .exited(.events(error))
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
            _ registration: Kernel.Event.Registration,
            limit: Swift.Int?
        ) async -> Result<Drain, Process.Error> {
            var buffer: [UInt8] = []
            var chunk = [UInt8](repeating: 0, count: 65_536)
            while true {
                let count: Swift.Int
                do throws(Process.Error) {
                    count = try await read(registration, into: &chunk)
                } catch {
                    guard Task.isCancelled else { return .failure(error) }
                    return .success(Drain(bytes: buffer))
                }
                guard count > 0 else { return .success(Drain(bytes: buffer)) }
                guard let limit, count > limit - buffer.count else {
                    buffer.append(contentsOf: chunk.prefix(count))
                    continue
                }
                buffer.append(contentsOf: chunk.prefix(Swift.max(limit - buffer.count, 0)))
                return .success(Drain(bytes: buffer, overflowed: true))
            }
        }

        private static func discard(_ registration: Kernel.Event.Registration) async -> Event {
            var chunk = [UInt8](repeating: 0, count: 65_536)
            while !Task.isCancelled {
                do throws(Process.Error) {
                    guard try await read(registration, into: &chunk) > 0 else { break }
                } catch {
                    break
                }
            }
            return .discarded
        }

        private static func read(
            _ registration: Kernel.Event.Registration,
            into chunk: inout [UInt8]
        ) async throws(Process.Error) -> Swift.Int {
            do throws(Kernel.Event.Failure) {
                return try await registration.perform(for: .read) { descriptor throws(Kernel.Event.Failure) -> Swift.Int? in
                    do throws(ISO.`9945`.Kernel.IO.Read.Error) {
                        return try chunk.withUnsafeMutableBufferPointer {
                            (raw: inout UnsafeMutableBufferPointer<UInt8>) throws(ISO.`9945`.Kernel.IO.Read.Error) -> Swift.Int in
                            try unsafe Swift.Int(
                                clamping: Kernel.IO.Read.read(descriptor, into: UnsafeMutableRawBufferPointer(raw))
                            )
                        }
                    } catch .blocking(.wouldBlock) {
                        return nil
                    } catch {
                        throw .right(.platform(error.code))
                    }
                }
            } catch {
                throw .events(error)
            }
        }
    }
#endif

#if IO && os(Windows)
    extension Process.Spawn {
        internal struct Child: Sendable {
            internal let control: Process.Child.Control
            internal let grace: Swift.Duration
        }
    }
#endif
