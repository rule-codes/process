#if !os(Windows)
    internal import Kernel
    internal import Synchronization

    extension Process.Spawn {
        internal struct Watchdog: ~Copyable {
            internal var thread: ISO.`9945`.Kernel.Thread.Handle?
            internal var shutdown: ISO.`9945`.Kernel.Pipe.Descriptors?
            internal let limit = Limit()
            internal init() {
                self.thread = nil
                self.shutdown = nil
            }
        }
    }
#endif
