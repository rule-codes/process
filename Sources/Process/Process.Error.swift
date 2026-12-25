#if !os(Windows)
    internal import Kernel
    public import Kernel_Event
    #if IO
        public import Thread_Event
    #endif
#else
    public import Windows_Kernel_File
    public import Windows_Kernel_Process
    #if IO
        public import Thread_Completion
    #endif
#endif

extension Process {

    @frozen public enum Error: Swift.Error, Sendable, Equatable, Hashable {

        case invalidPath(index: Int)

        case executableNotFound(Swift.String)

        #if !os(Windows)
            case spawn(ISO.`9945`.Kernel.Process.Error)

            case wait(ISO.`9945`.Kernel.Process.Error)

            case open(ISO.`9945`.Kernel.File.Open.Error)

            case launch(ISO.`9945`.Kernel.Process.Spawn.Failure)
        #else
            case spawn(Microsoft.Windows32.Kernel.Process.Error)

            case wait(Microsoft.Windows32.Kernel.Process.Error)

            case open(Microsoft.Windows32.Kernel.File.Open.Error)
        #endif

        case unrecognizedStatus

        case capture(Error::Error.Code)

        case streamPolicyUnsupported

        case platformUnsupported

        case cancelled

        #if IO && !os(Windows)
            case events(Kernel.Event.Failure)
        #endif

        #if IO && os(Windows)
            case completion(Kernel.Completion.Failure)
        #endif
    }
}
