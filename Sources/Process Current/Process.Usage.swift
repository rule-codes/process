public import Process
internal import Product_Macro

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
    @Memberwise
    @frozen public struct Usage: Sendable, Hashable {
        public var total: Total
        public var resident: Cardinal?
        public var peak: Cardinal?
        public var virtual: Cardinal?
        public var threads: Cardinal?
        public var descriptors: Cardinal?
    }
}

extension Process.Usage {
    public static var current: Self? {
        #if os(Windows)
            return nil
        #else
            return resources(of: .process).map(Self.init(process:))
        #endif
    }

    public static var children: Self? {
        #if os(Windows)
            return nil
        #else
            return resources(of: .children).map { Self(total: Total($0), peak: $0.peak) }
        #endif
    }

    #if !os(Windows)
        private init(process resources: ISO.`9945`.Kernel.Resource.Usage) {
            self.init(total: Total(process: resources), peak: resources.peak)
            #if os(Linux)
                let process = ISO.`9945`.Kernel.Process.ID.current
                do throws(Linux.Process.Error) {
                    let status = try Linux.Process.Status(of: process)
                    self.resident = status.resident
                    self.peak = status.peak
                    self.virtual = status.virtual
                    self.threads = status.threads
                } catch {}
                do throws(Linux.Process.Error) {
                    self.descriptors = try Linux.Process.Descriptors(of: process).count
                } catch {}
            #elseif os(macOS)
                let process = ISO.`9945`.Kernel.Process.ID.current
                do throws(Error::Error) {
                    let task = try Apple.Darwin.Kernel.Process.Task(of: process)
                    self.resident = task.resident
                    self.peak = max(resources.peak, task.resident)
                    self.virtual = task.virtual
                    self.threads = task.threads
                } catch {}
                do throws(Error::Error) {
                    self.descriptors = try Apple.Darwin.Kernel.Process.Descriptors(of: process).count
                } catch {}
            #endif
        }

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
