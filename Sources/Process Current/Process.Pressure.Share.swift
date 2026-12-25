public import Process

#if os(Linux)
    internal import Linux_Kernel_Process
#endif

extension Process.Pressure {
    @frozen public struct Share: Sendable, Hashable {
        public var some: Double
        public var full: Double?

        public init(some: Double, full: Double?) {
            self.some = some
            self.full = full
        }
    }
}
