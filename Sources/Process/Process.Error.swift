#if !os(Windows)
    internal import Kernel
#else
    internal import Windows_Kernel_Process
#endif

extension Process {

    public enum Error: Swift.Error, Sendable, Equatable, Hashable {

        case invalidPath(index: Int)

        case executableNotFound(Swift.String)

        #if !os(Windows)
            case spawn(ISO.`9945`.Kernel.Process.Error)

            case wait(ISO.`9945`.Kernel.Process.Error)
        #else
            case spawn(Windows.`32`.Kernel.Process.Error)

            case wait(Windows.`32`.Kernel.Process.Error)
        #endif

        case unrecognizedStatus

        case capture(Error::Error.Code)

        case streamPolicyUnsupported

        case platformUnsupported
    }
}

extension Process.Error {
    #if !os(Windows)
        @available(*, deprecated, message: "use ISO.`9945`.Kernel.Process.Error; renamed: cannot name a type spelled with backticks")
        public typealias Kernel = ISO.`9945`.Kernel.Process.Error
    #else
        @available(*, deprecated, message: "use Windows.`32`.Kernel.Process.Error; renamed: cannot name a type spelled with backticks")
        public typealias Kernel = Windows.`32`.Kernel.Process.Error
    #endif
}
