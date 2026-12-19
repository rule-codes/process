#if os(Windows)
    extension Process.Spawn {
        @usableFromInline
        // SAFETY: only the reader thread writes `result`, and it is read only after that thread is joined; the join orders the write before the read.
        internal final class _Drain: @unchecked Sendable {
            @usableFromInline
            internal var result: Result<[UInt8], Process.Error> = .success([])

            @usableFromInline
            internal init() {}
        }
    }
#endif
