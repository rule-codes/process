#if IO
    public import Either
    #if !os(Windows)
        internal import Kernel
        internal import Kernel_Event
        internal import Thread_Event
        internal import Thread_Event_Stream
    #else
        internal import Thread_Completion_Stream
        internal import Windows_Kernel_File
        internal import Windows_Kernel_Process
    #endif

    extension Process.Spawn {

        public static func running<Value, Failure: Swift.Error>(
            _ configuration: Configuration,
            ending: Ending? = nil,
            clock: some Swift.Clock<Swift.Duration> = ContinuousClock(),
            _ body: (inout Process.Child) async throws(Failure) -> Value
        ) async throws(Either<Process.Error, Failure>) -> Finished<Value> {
            var running: Process.Child
            do throws(Process.Error) {
                running = try await _running(configuration)
            } catch {
                throw .left(error)
            }

            let ending = ending ?? .terminating(within: configuration.grace)
            let control = running.control
            #if !os(Windows)
                let events = running.events
                let id = running.id
            #endif
            let (stops, stop) = AsyncStream.makeStream(of: Swift.Void.self)
            let supervision = Task {
                #if !os(Windows)
                    await _supervise(
                        control,
                        id: id,
                        ending: ending,
                        timeout: configuration.timeout,
                        until: stops,
                        on: events,
                        clock: clock
                    )
                #else
                    await _supervise(
                        control,
                        ending: ending,
                        timeout: configuration.timeout,
                        until: stops,
                        clock: clock
                    )
                #endif
            }

            let answer: Result<Value, Failure> = await withTaskCancellationHandler {
                do throws(Failure) {
                    return .success(try await body(&running))
                } catch {
                    return .failure(error)
                }
            } onCancel: {
                stop.finish()
            }

            if let input = running.input.take() { await input.close() }
            stop.finish()
            let expired = await supervision.value
            let status: Result<Process.Status, Process.Error>
            do throws(Process.Error) {
                status = .success(try control.reap())
            } catch {
                status = .failure(error)
            }
            if let output = running.output.take() { await output.close() }
            if let errors = running.errors.take() { await errors.close() }

            let value: Value
            switch answer {
            case .success(let answered): value = answered
            case .failure(let error): throw .right(error)
            }
            guard !Task.isCancelled else { throw .left(.cancelled) }
            switch status {
            case .success(let status): return Finished(status: status, expired: expired, value: value)
            case .failure(let error): throw .left(error)
            }
        }

        internal static func _pause(
            _ duration: Swift.Duration,
            on clock: some Swift.Clock<Swift.Duration>
        ) async {
            var left = duration
            do {
                while left > .zero {
                    let step = Swift.min(left, .seconds(Swift.Int32.max))
                    try await clock.sleep(for: step)
                    left -= step
                }
            } catch {

            }
        }
    }

    #if !os(Windows)
        extension Process.Spawn {

            private static func _running(
                _ configuration: Configuration
            ) async throws(Process.Error) -> Process.Child {
                guard !Task.isCancelled else { throw .cancelled }
                if case .bytes = configuration.stdin { throw .streamPolicyUnsupported }
                guard configuration.limit == nil else { throw .streamPolicyUnsupported }
                let events = try _events()

                var wiring = try Wiring(configuration, collecting: true, interactive: true)
                var actions = try _makeActions()
                try wiring.wire(into: &actions)
                try _addChdir(&actions, cwd: configuration.directory)

                let child = Child(id: try _spawnWithActions(configuration, actions: &actions), configuration)
                wiring.release()

                do throws(Process.Error) {
                    var input: Kernel.Descriptor.Writer?
                    var output: Kernel.Descriptor.Reader?
                    var errors: Kernel.Descriptor.Reader?
                    let feed = wiring.takeFeed()
                    let stdout = wiring.takeStdout()
                    let stderr = wiring.takeStderr()
                    do throws(Kernel.Event.Failure) {
                        if feed.isValid { input = try await Kernel.Descriptor.Writer(feed, on: events) }
                        if stdout.isValid { output = try await Kernel.Descriptor.Reader(stdout, on: events) }
                        if stderr.isValid { errors = try await Kernel.Descriptor.Reader(stderr, on: events) }
                    } catch {
                        throw .events(error)
                    }
                    #if os(Linux)
                        let process: Kernel.Process.Descriptor
                        do throws(Kernel.Process.Descriptor.Error) {
                            process = try Kernel.Process.Descriptor.create(pid: child.id)
                        } catch {
                            switch error {
                            case .create(let code): throw .capture(code)
                            case .interrupted: throw .cancelled
                            }
                        }
                        return Process.Child(
                            id: child.id,
                            process: process,
                            control: Process.Child.Control(child),
                            input: input,
                            output: output,
                            errors: errors,
                            events: events
                        )
                    #else
                        return Process.Child(
                            id: child.id,
                            control: Process.Child.Control(child),
                            input: input,
                            output: output,
                            errors: errors,
                            events: events
                        )
                    #endif
                } catch {
                    _abandon(child, Watchdog())
                    throw error
                }
            }

            private static func _supervise(
                _ control: Process.Child.Control,
                id: ISO.`9945`.Kernel.Process.ID,
                ending: Ending,
                timeout: Swift.Duration?,
                until stops: AsyncStream<Swift.Void>,
                on events: Kernel.Event.Actor,
                clock: some Swift.Clock<Swift.Duration>
            ) async -> Swift.Bool {
                let expired = await withTaskGroup(of: Process.Child.Cause.self) { group in
                    group.addTask {
                        await _exit(id, on: events)
                        return .exited
                    }
                    group.addTask {
                        for await _ in stops {}
                        return .stopped
                    }
                    if let timeout {
                        group.addTask {
                            await _pause(timeout, on: clock)
                            return .limit
                        }
                    }
                    var exited = false
                    var expired = false
                    waiting: while let cause = await group.next() {
                        switch cause {
                        case .exited: exited = true
                        case .stopped: break waiting

                        case .limit:
                            expired = !exited
                            break waiting
                        }
                    }
                    group.cancelAll()
                    return expired
                }

                for step in ending.steps {
                    if let signal = step.signal { control.end(signal) }
                    if await _exits(id, within: step.wait, on: events, clock: clock) { break }
                }
                control.end(.kill)
                await _exit(id, on: events)
                return expired
            }

            private static func _exits(
                _ id: ISO.`9945`.Kernel.Process.ID,
                within wait: Swift.Duration,
                on events: Kernel.Event.Actor,
                clock: some Swift.Clock<Swift.Duration>
            ) async -> Swift.Bool {
                await withTaskGroup(of: Process.Child.Cause.self) { group in
                    group.addTask {
                        await _exit(id, on: events)
                        return .exited
                    }
                    group.addTask {
                        await _pause(wait, on: clock)
                        return .limit
                    }
                    let first = await group.next()
                    group.cancelAll()
                    return first == .exited
                }
            }

            private static func _exit(
                _ id: ISO.`9945`.Kernel.Process.ID,
                on events: Kernel.Event.Actor
            ) async {
                do throws(Kernel.Event.Failure) {
                    try await events.wait(exit: id)
                } catch {

                }
            }
        }
    #else
        extension Process.Spawn {

            private static func _running(
                _ configuration: Configuration
            ) async throws(Process.Error) -> Process.Child {
                guard !Task.isCancelled else { throw .cancelled }
                if case .bytes = configuration.stdin { throw .streamPolicyUnsupported }
                guard configuration.limit == nil else { throw .streamPolicyUnsupported }
                guard !configuration.windows.suspended else { throw .platformUnsupported }
                let completion = try _completion()

                var wiring = try Wiring(configuration, collecting: true, interactive: true, overlapped: true)
                var actions = try _makeActions()
                try wiring.wire(into: &actions)
                let job = try _makeJob(configuration)
                let result = try _spawnWithActions(configuration, actions: actions, job: job)
                wiring.release()
                let id = result.processID
                let control = Process.Child.Control(
                    Process.Handle(processInfo: consume result, job: consume job),
                    group: configuration.group
                )

                do throws(Process.Error) {
                    var input: Microsoft.Windows32.Kernel.Descriptor.Writer?
                    var output: Microsoft.Windows32.Kernel.Descriptor.Reader?
                    var errors: Microsoft.Windows32.Kernel.Descriptor.Reader?
                    do throws(Kernel.Completion.Failure) {
                        if let end = wiring.input.take() {
                            input = try await Microsoft.Windows32.Kernel.Descriptor.Writer(pipe: end, on: completion)
                        }
                        if let end = wiring.stdout.take() {
                            output = try await Microsoft.Windows32.Kernel.Descriptor.Reader(pipe: end, on: completion)
                        }
                        if let end = wiring.stderr.take() {
                            errors = try await Microsoft.Windows32.Kernel.Descriptor.Reader(pipe: end, on: completion)
                        }
                    } catch {
                        throw .completion(error)
                    }
                    return Process.Child(id: id, control: control, input: input, output: output, errors: errors)
                } catch {
                    control.kill()
                    throw error
                }
            }

            private static func _supervise(
                _ control: Process.Child.Control,
                ending: Ending,
                timeout: Swift.Duration?,
                until stops: AsyncStream<Swift.Void>,
                clock: some Swift.Clock<Swift.Duration>
            ) async -> Swift.Bool {
                let expired = await withTaskGroup(of: Process.Child.Cause.self) { group in
                    group.addTask {
                        await _exit(control)
                        return .exited
                    }
                    group.addTask {
                        for await _ in stops {}
                        return .stopped
                    }
                    if let timeout {
                        group.addTask {
                            await _pause(timeout, on: clock)
                            return .limit
                        }
                    }
                    var exited = false
                    var expired = false
                    waiting: while let cause = await group.next() {
                        switch cause {
                        case .exited: exited = true
                        case .stopped: break waiting

                        case .limit:
                            expired = !exited
                            break waiting
                        }
                    }
                    group.cancelAll()
                    return expired
                }

                for step in ending.steps {
                    if let signal = step.signal, !control.end(signal) { continue }
                    if await _exits(control, within: step.wait, clock: clock) { break }
                }
                control.kill()
                await _exit(control)
                return expired
            }

            private static func _exits(
                _ control: Process.Child.Control,
                within wait: Swift.Duration,
                clock: some Swift.Clock<Swift.Duration>
            ) async -> Swift.Bool {
                await withTaskGroup(of: Process.Child.Cause.self) { group in
                    group.addTask {
                        await _exit(control)
                        return .exited
                    }
                    group.addTask {
                        await _pause(wait, on: clock)
                        return .limit
                    }
                    let first = await group.next()
                    group.cancelAll()
                    return first == .exited
                }
            }

            private static func _exit(_ control: Process.Child.Control) async {
                do throws(Process.Error) {
                    try await control.exited()
                } catch {

                }
            }
        }
    #endif
#endif
