#if Interface
    public import Interface
    public import Process

    extension Process {
        @Interface(inputConformances: ["Swift.Sendable"])
        public struct Running: Running.Interface, Sendable {
            public protocol Interface {
                func callAsFunction(_ configuration: Process.Spawn.Configuration) throws(Process.Error) -> Process.Output
            }
        }
    }

    extension Process.Running {
        public static var spawn: Self {
            Self { input throws(Process.Error) in try Process.Spawn.run(input.configuration) }
        }
    }
#endif
