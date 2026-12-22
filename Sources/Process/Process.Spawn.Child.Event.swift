#if IO && !os(Windows)
    internal import Kernel_Event
    internal import Thread_Event

    extension Process.Spawn.Child {
        internal enum Event: Sendable {
            case exited(Kernel.Event.Failure?)
            case drained(Stream, Result<[UInt8], Process.Error>)
            case limit
            case cancelled
            case overdue
        }
    }
#endif
