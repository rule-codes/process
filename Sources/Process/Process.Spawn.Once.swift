#if IO && os(Windows)
    internal import Synchronization

    extension Process.Spawn {

        internal final class Once<Value: ~Copyable & Sendable>: Sendable {
            // SAFETY: a task group's closure cannot consume what it captures; the task takes the value out once.
            private let value: Mutex<Value?>

            internal init(_ value: consuming Value) {
                self.value = Mutex(value)
            }
        }
    }

    extension Process.Spawn.Once where Value: ~Copyable {

        internal func take() -> Value? {
            value.withLock { $0.take() }
        }

        internal func give(_ returned: consuming sending Value) {
            var back: Value? = returned
            value.withLock { $0 = back.take() }
        }
    }
#endif
