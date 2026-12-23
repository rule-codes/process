#if !os(Windows)
    public import Kernel
#endif

extension Process.Stream {

    public struct Descriptor: Sendable, Equatable, Hashable {

        #if !os(Windows)
            internal let lent: Kernel.Descriptor.Lent

            public init(_ descriptor: borrowing Kernel.Descriptor) {
                self.lent = .init(descriptor)
            }
        #endif
    }
}
