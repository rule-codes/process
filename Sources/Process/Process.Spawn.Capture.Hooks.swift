#if os(Windows)
    internal import Windows_Kernel_Thread
    internal import Windows_Kernel_Process

    extension Process.Spawn.Capture {
        internal struct Hooks: Sendable {
            internal var termination:
                @Sendable (borrowing Microsoft.Windows.`32`.Kernel.Process.Job) throws(Microsoft.Windows.`32`.Kernel.Process.Error)
                    -> Void = { try $0.terminate(code: 1) }
            internal var launch:
                @Sendable (@escaping @Sendable () -> Void) throws(Microsoft.Windows.`32`.Kernel.Thread.Error)
                    -> Microsoft.Windows.`32`.Kernel.Thread.Handle = {
                        try Microsoft.Windows.`32`.Kernel.Thread.create($0)
                    }
            internal var read: @Sendable (UInt, Process.Spawn._StdioSlot) -> Result<[UInt8], Process.Error> = {
                raw,
                _ in
                Process.Spawn._drainRawHandle(raw)
            }
            internal var waited: @Sendable (() throws(Process.Error) -> Process.Status) -> Void = { _ in
            }
        }
    }
#endif
