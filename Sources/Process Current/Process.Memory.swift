public import Process
internal import Product_Macro

#if os(Linux)
    internal import Linux_Kernel_Process
    internal import Error
#endif

extension Process {
    @Memberwise
    @frozen public struct Memory: Sendable, Hashable {
        public var anonymous: Cardinal?
        public var huge: Cardinal?
    }
}

extension Process.Memory {
    public static var current: Self? {
        #if os(Linux)
            var memory = Self(anonymous: nil, huge: nil)
            do throws(Linux.Process.Error) {
                let rollup = try Linux.Process.Rollup(of: ISO.`9945`.Kernel.Process.ID.current)
                memory.anonymous = rollup.anonymous
                memory.huge = rollup.huge
            } catch {}
            return memory
        #else
            return nil
        #endif
    }
}
