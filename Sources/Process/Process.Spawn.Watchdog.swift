#if !os(Windows)
    internal import Kernel
    internal import Synchronization

    extension Process.Spawn {
        internal struct Watchdog: ~Copyable {
            internal var thread: ISO.`9945`.Kernel.Thread.Handle?
            internal var shutdown: ISO.`9945`.Kernel.Pipe.Descriptors?
            internal var excess: ISO.`9945`.Kernel.Pipe.Descriptors?
            internal var limit: Limit?
            internal init() {
                self.thread = nil
                self.shutdown = nil
                self.excess = nil
                self.limit = nil
            }
        }
    }

    extension Process.Spawn.Watchdog {
        internal borrowing func overflow() {
            switch excess {
            case .some(let pipe): Process.Spawn._writeWakeByte(pipe.write)
            case nil: break
            }
        }
    }
#endif
