public import Process
internal import Product_Macro

#if os(Linux)
    internal import Linux_Kernel_Process
    internal import Process_Current_Shims
    internal import Error
#endif

extension Process {
    @Memberwise
    @frozen public struct Memory: Sendable, Hashable {
        public var anonymous: Cardinal?
        public var huge: Cardinal?
        public var committed: Cardinal?
    }
}

extension Process.Memory {
    public static var current: Self? {
        #if os(Linux)
            var memory = Self(anonymous: nil, huge: nil, committed: nil)
            do throws(Linux.Process.Error) {
                let rollup = try Linux.Process.Rollup(of: ISO.`9945`.Kernel.Process.ID.current)
                memory.anonymous = rollup.anonymous
                memory.huge = rollup.huge
            } catch {}
            let committed = swift_process_allocator_committed()
            if committed > 0 { memory.committed = Cardinal(UInt(committed)) }
            return memory
        #else
            return nil
        #endif
    }
}
