#if os(Linux)
    internal import Linux_Kernel_Process
#endif

extension Process {
    @frozen public struct Usage: Sendable, Hashable {
        public var resident: Cardinal
        public var peak: Cardinal
        public var threads: Cardinal
        public var descriptors: Cardinal

        public init(resident: Cardinal, peak: Cardinal, threads: Cardinal, descriptors: Cardinal) {
            self.resident = resident
            self.peak = peak
            self.threads = threads
            self.descriptors = descriptors
        }
    }
}

extension Process.Usage {
    public static var current: Self? {
        #if os(Linux)
            let process = ISO.`9945`.Kernel.Process.ID.current
            do throws(Linux.Process.Error) {
                let status = try Linux.Process.Status(of: process)
                return Self(
                    resident: status.resident,
                    peak: status.peak,
                    threads: status.threads,
                    descriptors: try Linux.Process.Descriptors(of: process).count
                )
            } catch {
                return nil
            }
        #else
            return nil
        #endif
    }
}
