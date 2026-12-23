#if IO && !os(Windows)
    extension Process.Spawn.Child {
        internal struct Ending: Sendable {
            internal var stdout: [UInt8]?
            internal var stderr: [UInt8]?
            internal var failure: Process.Error?
            internal var expired = false
            internal var overflowed: Process.Output.Overflow = []
            internal var draining: Swift.Int
            private var exited = false
            private var stopping = false
            private var leaving = false

            internal init(draining: Swift.Int) {
                self.draining = draining
            }
        }
    }

    extension Process.Spawn.Child.Ending {

        internal var lingering: Swift.Bool {
            exited && draining > 0 && !overflowed.isEmpty
        }

        internal var complete: Swift.Bool {
            exited && (draining == 0 || failure != nil)
        }

        internal mutating func take(_ event: Process.Spawn.Child.Event) -> Step {
            switch event {
            case .exited(let error):
                exited = true
                guard let error else { return stopping ? .kill : .none }
                return fail(.events(error))

            case .drained(let stream, .success(let drained)):
                draining -= 1
                switch stream {
                case .stdout: stdout = drained.bytes
                case .stderr: stderr = drained.bytes
                }
                guard drained.overflowed else { return .none }
                overflowed.insert(stream == .stdout ? .stdout : .stderr)
                return stop()

            case .fed(let error):
                draining -= 1
                guard let error else { return .none }
                return fail(error)

            case .discarded: return .none

            case .settled:
                leaving = true
                return .leave

            case .drained(_, .failure(let error)): return fail(error)

            case .limit:
                if !exited, !stopping { expired = true }
                return stop()

            case .cancelled:
                guard !leaving else { return .none }
                failure = failure ?? .cancelled
                return stop()

            case .overdue: return .kill
            }
        }

        private mutating func fail(_ error: Process.Error) -> Step {
            failure = failure ?? error
            stopping = true
            return .kill
        }

        private mutating func stop() -> Step {
            guard !exited else { return .kill }
            guard !stopping else { return .none }
            stopping = true
            return .terminate
        }
    }
#endif
