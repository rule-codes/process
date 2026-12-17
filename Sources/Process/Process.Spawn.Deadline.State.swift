#if os(Windows)
    internal import Windows_Kernel_Process
    internal import Windows_Kernel_Thread

    extension Process.Spawn.Deadline {
        internal struct State: ~Copyable, Sendable {
            internal var started: ContinuousClock.Instant?
            internal var outcome: Outcome = .waiting
            internal var job: Microsoft.Windows.`32`.Kernel.Process.Job?
            internal var thread: Microsoft.Windows.`32`.Kernel.Thread.Handle?

            internal init(job: consuming Microsoft.Windows.`32`.Kernel.Process.Job) {
                self.job = consume job
            }
        }
    }
#endif
