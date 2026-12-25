#if IO
    extension Process.Spawn.Child.Event {
        internal enum Stream: Sendable {
            case stdout
            case stderr
        }
    }
#endif
