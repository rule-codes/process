#if os(Windows)
    internal import Synchronization
    internal import Windows_Kernel_Process
    internal import Windows_Kernel_Thread

    extension Process.Spawn {
        @usableFromInline
        internal final class Deadline: Sendable {
            private let event: Microsoft.Windows32.Kernel.Event
            private let termination:
                @Sendable (borrowing Microsoft.Windows32.Kernel.Process.Job) throws(Microsoft.Windows32.Kernel.Process.Error)
                    -> Void
            private let timeout: Swift.Duration
            private let keepsChildren: Swift.Bool
            // SAFETY: the watcher is a Windows thread that blocks on the deadline event, and the spawning caller finishes synchronously; neither can await an actor.
            private let state: Mutex<State>

            internal init(
                timeout: Swift.Duration,
                keepsChildren: Swift.Bool = false,
                termination:
                    @escaping @Sendable (borrowing Microsoft.Windows32.Kernel.Process.Job)
                    throws(Microsoft.Windows32.Kernel.Process.Error) -> Void = { (job: borrowing Microsoft.Windows32.Kernel.Process.Job) throws(Microsoft.Windows32.Kernel.Process.Error) in
                        try job.terminate(code: 1)
                    }
            ) throws(Process.Error) {
                do throws(Microsoft.Windows32.Kernel.Process.Error) {
                    let job = try Microsoft.Windows32.Kernel.Process.Job()
                    try job.limit(.killOnClose)
                    self.state = Mutex(State(job: job))
                } catch {
                    throw Self.failure(error)
                }
                do throws(Microsoft.Windows32.Kernel.Event.Error) {
                    self.event = try Microsoft.Windows32.Kernel.Event()
                } catch {
                    switch error {
                    case .platform(let code): throw .capture(code)
                    }
                }
                self.timeout = timeout
                self.keepsChildren = keepsChildren
                self.termination = termination
            }
        }
    }

    extension Process.Spawn.Deadline {
        internal func start(
            at started: ContinuousClock.Instant = ContinuousClock().now,
            before: @escaping @Sendable () -> Void = {}
        ) throws(Process.Error) {
            state.withLock { $0.started = started }
            do throws(Microsoft.Windows32.Kernel.Thread.Error) {
                let watcher = try Microsoft.Windows32.Kernel.Thread.create { [self] in
                    before()
                    watch(since: started)
                }
                state.withLock { $0.thread = watcher }
            } catch {
                switch error {
                case .create(let failure), .index(let failure), .join(let failure), .description(let failure),
                    .priority(let failure):
                    throw .capture(failure.code)
                }
            }
        }

        internal func finish(
            _ status: Process.Status,
            observing: () -> ContinuousClock.Instant = { ContinuousClock().now },
            claiming: () -> Void = {}
        ) throws(Process.Error) -> Process.Status {
            let expired = state.withLock {
                guard case .waiting = $0.outcome, let started = $0.started else { return false }
                if started.duration(to: observing()) >= timeout {
                    $0.outcome = .expired
                    return true
                }
                $0.outcome = .complete
                return false
            }
            claiming()
            if expired { terminate() }
            try wake()
            join()
            switch state.withLock({ $0.outcome }) {
            case .complete:
                guard !keepsChildren else { return status }
                do throws(Microsoft.Windows32.Kernel.Process.Error) {
                    try job {
                        (
                            job: borrowing Microsoft.Windows32.Kernel.Process.Job
                        )
                            throws(Microsoft.Windows32.Kernel.Process.Error) in
                        try job.limit([])
                    }
                } catch {
                    throw Self.failure(error)
                }
                return status

            case .expired: return .signaled(signal: 9)
            case .failure(let error): throw error
            case .waiting, .cancelled: throw .unrecognizedStatus
            }
        }

        internal func cancel() {
            state.withLock { (state: inout State) in
                switch state.outcome {
                case .complete: return

                case .waiting: state.outcome = .cancelled

                case .expired, .failure, .cancelled: break
                }
                terminate(&state)
            }
            do throws(Process.Error) {
                try wake()
            } catch {
                state.withLock { $0.outcome = .failure(error) }
            }
            join()
        }

        private func watch(since started: ContinuousClock.Instant) {
            guard timeout > .zero else {
                expire(failure: nil)
                return
            }
            while true {
                let remaining = timeout - started.duration(to: ContinuousClock().now)
                do throws(Microsoft.Windows32.Kernel.Event.Error) {
                    if try event.wait(timeout: Self.milliseconds(remaining)) { return }
                } catch {
                    switch error {
                    case .platform(let code): expire(failure: .capture(code))
                    }
                    return
                }
                if started.duration(to: ContinuousClock().now) >= timeout {
                    expire(failure: nil)
                    return
                }
            }
        }

        private func expire(failure: Process.Error?) {
            state.withLock { (state: inout State) in
                guard case .waiting = state.outcome else { return }
                state.outcome = failure.map(Outcome.failure) ?? .expired
                terminate(&state)
            }
        }

        internal func job<Result: ~Copyable>(
            _ body: (borrowing Microsoft.Windows32.Kernel.Process.Job) throws(Microsoft.Windows32.Kernel.Process.Error) ->
                Result
        ) throws(Microsoft.Windows32.Kernel.Process.Error) -> Result {
            try state.withLock { (state: inout State) throws(Microsoft.Windows32.Kernel.Process.Error) -> Result in
                switch state.job {
                case .some(let job): return try body(job)
                case .none: throw .create(.win32(6))
                }
            }
        }

        private func terminate() {
            state.withLock { terminate(&$0) }
        }

        private func terminate(_ state: inout State) {
            let failure: Process.Error?
            switch state.job {
            case .some(let owned):
                do throws(Microsoft.Windows32.Kernel.Process.Error) {
                    try termination(owned)
                    failure = nil
                } catch {
                    failure = Self.failure(error)
                }

            case .none: return
            }
            guard let failure else { return }
            state.job = nil
            state.outcome = .failure(failure)
        }

        private func wake() throws(Process.Error) {
            do throws(Microsoft.Windows32.Kernel.Event.Error) {
                try event.signal()
            } catch {
                switch error {
                case .platform(let code): throw .capture(code)
                }
            }
        }

        private func join() {
            let watcher = state.withLock { $0.thread.take() }
            do throws(Microsoft.Windows32.Kernel.Thread.Error) {
                try watcher?.join()
            } catch {

            }
        }

        private static func failure(_ error: Microsoft.Windows32.Kernel.Process.Error) -> Process.Error {
            switch error {
            case .create(let code), .wait(let code): return .capture(code)
            case .platform(let failure): return .capture(failure.code)
            }
        }

        private static func milliseconds(_ remaining: Swift.Duration) -> UInt32 {
            guard remaining > .zero else { return 0 }
            let (seconds, attoseconds) = remaining.components
            guard seconds < Int64(UInt32.max / 1000) else { return UInt32.max - 1 }
            let fraction = (attoseconds + 999_999_999_999_999) / 1_000_000_000_000_000
            return UInt32(min(seconds * 1000 + fraction, Int64(UInt32.max - 1)))
        }
    }
#endif
