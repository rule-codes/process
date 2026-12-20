#if !os(Windows)
    public import Kernel
    internal import Kernel_Event
#endif

#if IO
    #if !os(Windows)
        internal import Thread_Event
    #endif
#endif

#if os(Windows)
    internal import Windows_Kernel_Process
#endif

extension Process {

    @frozen public struct Handle: ~Copyable, Sendable {
        #if !os(Windows)

            public let id: ISO.`9945`.Kernel.Process.ID
        #else

            @usableFromInline
            internal var _spawnResult: Microsoft.Windows.`32`.Kernel.Process.Spawn.Result

            public let id: UInt32
        #endif

        #if !os(Windows)
            @usableFromInline
            internal init(id: ISO.`9945`.Kernel.Process.ID) {
                self.id = id
            }
        #else

            @usableFromInline
            internal init(processInfo: consuming Microsoft.Windows.`32`.Kernel.Process.Spawn.Result) {

                self.id = processInfo.processID
                self._spawnResult = consume processInfo
            }
        #endif
    }
}

extension Process.Handle {
    #if !os(Windows)

        public consuming func wait() throws(Process.Error) -> Process.Status {
            let pid = self.id
            let result: ISO.`9945`.Kernel.Process.Wait.Result?
            do throws(ISO.`9945`.Kernel.Process.Error) {
                result = try Kernel.Process.Wait.wait(.process(pid))
            } catch {
                throw .wait(error)
            }
            guard let status = result?.status,
                let lifted = Process.Status(status)
            else {
                throw .unrecognizedStatus
            }
            return lifted
        }
    #else

        public consuming func wait() throws(Process.Error) -> Process.Status {

            do throws(Microsoft.Windows.`32`.Kernel.Process.Error) {
                try Microsoft.Windows.`32`.Kernel.Process.wait(self._spawnResult.processHandle)
                let exitCode = try Microsoft.Windows.`32`.Kernel.Process.Exit.code(of: self._spawnResult.processHandle)
                return .exited(code: Int32(bitPattern: exitCode))
            } catch {
                throw .wait(error)
            }
        }
    #endif
}

#if IO && !os(Windows)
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
