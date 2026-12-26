#if !os(Windows) || IO
    #if !os(Windows)
        internal import Kernel
    #endif

    extension Process.Spawn {
        internal struct Child: Sendable {
            #if os(Windows)
                internal let control: Process.Child.Control
                internal let grace: Swift.Duration
            #else
                internal let id: ISO.`9945`.Kernel.Process.ID
                internal let grace: Swift.Duration
                internal let group: Process.Spawn.Group
            #endif
        }
    }
#endif

#if !os(Windows)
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
    internal import Byte
    internal import Synchronization
    internal import Thread_Completion_Stream
    internal import Windows_Kernel_File
    internal import Windows_Kernel_Process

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
