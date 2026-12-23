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

extension Process.Usage {
    @frozen public struct Total: Sendable, Hashable {
        public var user: Swift.Duration
        public var system: Swift.Duration
        public var faults: Faults
        public var switches: Switches
        public var storage: Bytes?
        public var calls: Bytes?

        public init(
            user: Swift.Duration,
            system: Swift.Duration,
            faults: Faults,
            switches: Switches,
            storage: Bytes? = nil,
            calls: Bytes? = nil
        ) {
            self.user = user
            self.system = system
            self.faults = faults
            self.switches = switches
            self.storage = storage
            self.calls = calls
        }
    }
}

extension Process.Usage.Total {
    public static var current: Self? {
        #if os(Windows)
            return nil
        #else
            return Process.Usage.resources(of: .process).map(Self.init(process:))
        #endif
    }

    public func since(_ earlier: Self) -> Self {
        Self(
            user: max(.zero, user - earlier.user),
            system: max(.zero, system - earlier.system),
            faults: faults.since(earlier.faults),
            switches: switches.since(earlier.switches),
            storage: storage.flatMap { later in earlier.storage.map { later.since($0) } },
            calls: calls.flatMap { later in earlier.calls.map { later.since($0) } }
        )
    }
}

#if !os(Windows)
    extension Process.Usage.Total {
        init(_ resources: ISO.`9945`.Kernel.Resource.Usage) {
            self.init(
                user: resources.user,
                system: resources.system,
                faults: .init(minor: resources.faults.minor, major: resources.faults.major),
                switches: .init(
                    voluntary: resources.switches.voluntary,
                    involuntary: resources.switches.involuntary
                )
            )
        }

        init(process resources: ISO.`9945`.Kernel.Resource.Usage) {
            self.init(resources)
            #if os(Linux)
                do throws(Linux.Process.Error) {
                    let transfer = try Linux.Process.Transfer(of: .current)
                    storage = .init(read: transfer.storage.read, written: transfer.storage.written)
                    calls = .init(read: transfer.calls.read, written: transfer.calls.written)
                } catch {}
            #elseif os(macOS)
                do throws(Error::Error) {
                    let stored = try Apple.Darwin.Kernel.Process.Storage(of: .current)
                    storage = .init(read: stored.read, written: stored.written)
                } catch {}
            #endif
        }
    }
#endif
