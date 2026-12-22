#if IO && !os(Windows)
    internal import Kernel_Event
    internal import Thread_Event

    extension Process.Spawn.Child.Event {
        internal enum Stream: Sendable {
            case stdout
            case stderr
        }
    }
#endif
