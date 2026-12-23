#if IO && !os(Windows)
    extension Process.Spawn.Child {
        internal struct Drain: Sendable {
            internal let bytes: [UInt8]
            internal var overflowed = false
        }
    }
#endif
