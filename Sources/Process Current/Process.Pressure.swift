public import Process

#if os(Linux)
    internal import Linux_Kernel_Process
#endif

extension Process {
    @frozen public struct Pressure: Sendable, Hashable {
        public var memory: Share?
        public var processor: Share?
        public var io: Share?

        public init(memory: Share?, processor: Share?, io: Share?) {
            self.memory = memory
            self.processor = processor
            self.io = io
        }
    }
}

extension Process.Pressure {
    public static var current: Self? {
        #if os(Linux)
            func share(_ resource: Linux.Pressure.Resource) -> Share? {
                do throws(Linux.Process.Error) {
                    return try Linux.Pressure(of: resource).map { Share(some: $0.some, full: $0.full) }
                } catch {
                    return nil
                }
            }
            let pressure = Self(memory: share(.memory), processor: share(.cpu), io: share(.io))
            guard pressure != Self(memory: nil, processor: nil, io: nil) else { return nil }
            return pressure
        #else
            return nil
        #endif
    }
}
