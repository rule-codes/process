#if !os(Windows)
    public import Kernel
#endif

extension Process.Spawn {

    public enum Group: Sendable, Equatable, Hashable {

        case inherited

        case own

        #if !os(Windows)
            case id(ISO.`9945`.Kernel.Process.Group.ID)
        #endif
    }
}
