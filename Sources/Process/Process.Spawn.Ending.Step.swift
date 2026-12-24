#if !os(Windows)
    internal import Kernel

    extension Process.Spawn.Ending {

        public struct Step: Sendable, Equatable, Hashable {

            public var signal: Kernel.Signal.Number?

            public var wait: Swift.Duration

            public init(_ signal: Kernel.Signal.Number?, wait: Swift.Duration) {
                self.signal = signal
                self.wait = wait
            }
        }
    }
#endif
