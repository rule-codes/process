#if IO && !os(Windows)
    extension Process.Spawn.Child.Ending {
        internal enum Step: Sendable {
            case none
            case terminate
            case kill
            case leave
        }
    }
#endif
