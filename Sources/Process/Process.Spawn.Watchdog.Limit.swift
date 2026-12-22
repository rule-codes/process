#if !os(Windows)
    internal import Kernel
    internal import Synchronization

    extension Process.Spawn.Watchdog {
        internal final class Limit: Sendable {
            internal let expired = Atomic<Swift.Bool>(false)
        }
    }
#endif
