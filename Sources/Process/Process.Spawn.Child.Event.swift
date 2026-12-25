#if IO

    extension Process.Spawn.Child {
        internal enum Event: Sendable {
            case exited(Process.Error?)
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
