#if !os(Windows)
    internal import Kernel
#endif

extension Process.Spawn {

    public struct Ending: Sendable, Equatable, Hashable {

        public var steps: [Step]

        public init(_ steps: [Step]) {
            self.steps = steps
        }
    }
}

extension Process.Spawn.Ending {

    public static func terminating(within grace: Swift.Duration) -> Self {
        #if !os(Windows)
            Self(grace > .zero ? [Step(.terminate, wait: grace)] : [])
        #else
            Self(grace > .zero ? [Step(.interrupt, wait: grace)] : [])
        #endif
    }
}
