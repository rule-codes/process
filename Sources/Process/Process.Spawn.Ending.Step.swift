#if !os(Windows)
    public import Kernel
#endif

extension Process.Spawn.Ending {

    public struct Step: Sendable, Equatable, Hashable {

        #if !os(Windows)
            public var signal: Kernel.Signal.Number?

            public var wait: Swift.Duration

            public init(_ signal: Kernel.Signal.Number?, wait: Swift.Duration) {
                self.signal = signal
                self.wait = wait
            }
        #else
            public var signal: Signal?

            public var wait: Swift.Duration

            public init(_ signal: Signal?, wait: Swift.Duration) {
                self.signal = signal
                self.wait = wait
            }
        #endif
    }
}
