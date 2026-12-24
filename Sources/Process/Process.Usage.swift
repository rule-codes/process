#if os(Linux)
    internal import Linux_Kernel_Process
#endif
#if os(macOS)
    internal import Apple_Darwin_Kernel_Process
#endif
#if !os(Windows)
    internal import Error
    internal import ISO_9945_Kernel_System
#endif

extension Process {
    @frozen public struct Usage: Sendable, Hashable {
        public var total: Total
        public var resident: Cardinal?
        public var peak: Cardinal?
        public var virtual: Cardinal?
        public var threads: Cardinal?
        public var descriptors: Cardinal?

        public init(
            total: Total,
            resident: Cardinal? = nil,
            peak: Cardinal? = nil,
            virtual: Cardinal? = nil,
            threads: Cardinal? = nil,
            descriptors: Cardinal? = nil
        ) {
            self.total = total
            self.resident = resident
            self.peak = peak
            self.virtual = virtual
            self.threads = threads
            self.descriptors = descriptors
        }
    }
}

extension Process.Usage {
    public static var current: Self? {
        #if os(Windows)
            return nil
        #else
            guard let resources = resources(of: .process) else { return nil }
            var usage = Self(total: Total(process: resources), peak: resources.peak)
            #if os(Linux)
                let process = ISO.`9945`.Kernel.Process.ID.current
                do throws(Linux.Process.Error) {
                    let status = try Linux.Process.Status(of: process)
                    usage.resident = status.resident
                    usage.peak = status.peak
                    usage.virtual = status.virtual
                    usage.threads = status.threads
                } catch {}
                do throws(Linux.Process.Error) {
                    usage.descriptors = try Linux.Process.Descriptors(of: process).count
                } catch {}
            #elseif os(macOS)
                let process = ISO.`9945`.Kernel.Process.ID.current
                do throws(Error::Error) {
                    let task = try Apple.Darwin.Kernel.Process.Task(of: process)
                    usage.resident = task.resident
                    usage.peak = max(resources.peak, task.resident)
                    usage.virtual = task.virtual
                    usage.threads = task.threads
                } catch {}
                do throws(Error::Error) {
                    usage.descriptors = try Apple.Darwin.Kernel.Process.Descriptors(of: process).count
                } catch {}
            #endif
            return usage
        #endif
    }

    public static var children: Self? {
        #if os(Windows)
            return nil
        #else
            guard let resources = resources(of: .children) else { return nil }
            return Self(total: Total(resources), peak: resources.peak)
        #endif
    }

    #if !os(Windows)
        static func resources(
            of scope: ISO.`9945`.Kernel.Resource.Usage.Scope
        ) -> ISO.`9945`.Kernel.Resource.Usage? {
            do throws(Error::Error) {
                return try ISO.`9945`.Kernel.Resource.Usage.get(scope)
            } catch {
                return nil
            }
        }
    #endif
}
