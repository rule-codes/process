#if IO && !os(Windows)
    import Kernel
    import Thread_Event

    extension Process.Handle {

        public consuming func wait() async throws(Process.Error) -> Process.Status {
            do throws(Kernel.Event.Failure) {
                try await Kernel.Event.Actor.shared().wait(exit: id)
            } catch {
                throw .events(error)
            }
            return try reap(consume self)
        }
    }

    private func reap(_ handle: consuming Process.Handle) throws(Process.Error) -> Process.Status {
        try handle.wait()
    }
#endif
