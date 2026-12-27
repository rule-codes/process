#if os(Windows)
    internal import Synchronization

    extension Process.Spawn {
        internal final class _Drain: Sendable {
            // SAFETY: a lock, because the reader is a Windows thread that cannot await an actor.
            private let result = Mutex<Result<[UInt8], Process.Error>>(.success([]))
        }
    }

    extension Process.Spawn._Drain {
        internal func finish(_ drained: Result<[UInt8], Process.Error>) {
            result.withLock { $0 = drained }
        }

        internal func get() throws(Process.Error) -> [UInt8] {
            try result.withLock { $0 }.get()
        }
    }
#endif
