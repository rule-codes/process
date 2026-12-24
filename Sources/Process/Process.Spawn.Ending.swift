#if !os(Windows)
    internal import Kernel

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
            Self(grace > .zero ? [Step(.terminate, wait: grace)] : [])
        }
    }
#endif
