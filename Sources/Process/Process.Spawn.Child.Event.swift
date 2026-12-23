#if IO && !os(Windows)
    internal import Kernel_Event
    internal import Thread_Event

    extension Process.Spawn.Child {
        internal enum Event: Sendable {
            case exited(Kernel.Event.Failure?)
            case drained(Stream, Result<Process.Spawn.Child.Drain, Process.Error>)
            case fed(Process.Error?)
            case discarded
            case settled
            case limit
            case cancelled
            case overdue
        }
    }
#endif
