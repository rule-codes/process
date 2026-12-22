#if IO && !os(Windows)
    extension Process.Spawn.Child {
        internal struct Ending: Sendable {
            internal var stdout: [UInt8]?
            internal var stderr: [UInt8]?
            internal var failure: Process.Error?
            internal var expired = false
            internal var draining: Swift.Int
            private var exited = false
            private var stopping = false

            internal init(draining: Swift.Int) {
                self.draining = draining
            }
        }
    }

    extension Process.Spawn.Child.Ending {

        internal var complete: Swift.Bool {
            exited && (draining == 0 || failure != nil)
        }

        internal mutating func take(_ event: Process.Spawn.Child.Event) -> Step {
            switch event {
            case .exited(let error):
                exited = true
                guard let error else { return stopping ? .kill : .none }
                return fail(.events(error))

            case .drained(let stream, .success(let bytes)):
                draining -= 1
                switch stream {
                case .stdout: stdout = bytes
                case .stderr: stderr = bytes
                }
                return .none

            case .drained(_, .failure(let error)): return fail(error)

            case .limit:
                if !exited, !stopping { expired = true }
                return stop()

            case .cancelled:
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
