#if !os(Windows)
    public import Kernel
#else
    public import Windows_Kernel_File
#endif

extension Process.Stream {

    public struct Descriptor: Sendable, Equatable, Hashable {

        #if !os(Windows)
            internal let lent: Kernel.Descriptor.Lent

            public init(_ descriptor: borrowing Kernel.Descriptor) {
                self.lent = .init(descriptor)
            }
        #else
            internal let lent: UInt

            public init(_ descriptor: borrowing Microsoft.Windows32.Kernel.Descriptor) {
                self.lent = descriptor._rawValue
            }
        #endif
    }
}
