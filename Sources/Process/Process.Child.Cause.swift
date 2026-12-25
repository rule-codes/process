#if IO
    extension Process.Child {
        internal enum Cause: Sendable {
            case exited
            case stopped
            case limit
        }
    }
#endif
