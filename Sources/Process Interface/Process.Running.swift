#if Interface
    public import Interface
    public import Process

    extension Process {
        /// Running a program as something asked for: "run this, give me what it left". `Process.Running.spawn`
        /// answers by starting the program and waiting for it; a test answers with a value it made itself.
        @Interface(inputConformances: ["Swift.Sendable"])
        public struct Running: Running.Interface, Sendable {
            public protocol Interface {
                /// The program's exit status and what it wrote to each piped stream. The call blocks its thread
                /// until the program has ended.
                func callAsFunction(_ configuration: Process.Spawn.Configuration) throws(Process.Error) -> Process.Output
            }
        }
    }

    extension Process.Running {
        /// Running answered by `Process.Spawn.run(_:)`.
        public static var spawn: Self {
            Self { input throws(Process.Error) in try Process.Spawn.run(input.configuration) }
        }
    }
#endif
