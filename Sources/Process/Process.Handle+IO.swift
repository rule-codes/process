#if IO && !os(Windows)
    import Kernel
    import IO_Kernel

    extension Process.Handle {

        /// Waits for the process to exit and returns how it ended, without holding a thread.
        ///
        /// The exit arrives on `Kernel.Event.Actor.shared()`; the synchronous `wait()` then
        /// takes the status, which no longer blocks. Cancelling the task ends the wait with
        /// `.events(.left(.cancelled))` and leaves the process running and not waited for.
        public consuming func wait() async throws(Process.Error) -> Process.Status {
            do throws(Kernel.Event.Failure) {
                try await Kernel.Event.Actor.shared().wait(exit: id)
            } catch {
                throw .events(error)
            }
            return try reap(consume self)
        }
    }

    /// The synchronous wait, named apart so the async `wait()` cannot resolve to itself.
    private func reap(_ handle: consuming Process.Handle) throws(Process.Error) -> Process.Status {
        try handle.wait()
    }
#endif
