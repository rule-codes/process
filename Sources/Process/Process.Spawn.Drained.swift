#if !os(Windows)
    extension Process.Spawn {
        internal struct Drained {
            internal var stdout: [UInt8] = []
            internal var stderr: [UInt8] = []
            internal var overflowed: Process.Output.Overflow = []
        }
    }
#endif
