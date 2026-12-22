#if !os(Windows)
    public import Kernel
#endif

#if os(Windows)
    internal import Windows_Kernel_Process
#endif

extension Process {

    @frozen public struct Handle: ~Copyable, Sendable {
        #if !os(Windows)

            public let id: ISO.`9945`.Kernel.Process.ID

            @usableFromInline
            internal let grace: Swift.Duration

            @usableFromInline
            internal let group: Process.Spawn.Group
        #else

            @usableFromInline
            internal var _spawnResult: Microsoft.Windows32.Kernel.Process.Spawn.Result

            public let id: UInt32
        #endif

        #if !os(Windows)
            @usableFromInline
            internal init(
                id: ISO.`9945`.Kernel.Process.ID,
                grace: Swift.Duration = Process.Spawn.Configuration.grace,
                group: Process.Spawn.Group = .inherited
            ) {
                self.id = id
                self.grace = grace
                self.group = group
            }
        #else

            @usableFromInline
            internal init(processInfo: consuming Microsoft.Windows32.Kernel.Process.Spawn.Result) {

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

            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                try Microsoft.Windows32.Kernel.Process.wait(self._spawnResult.processHandle)
                let exitCode = try Microsoft.Windows32.Kernel.Process.Exit.code(of: self._spawnResult.processHandle)
                return .exited(code: Int32(bitPattern: exitCode))
            } catch {
                throw .wait(error)
            }
        }
    #endif
}

#if !os(Windows)
    extension Process.Handle {
        internal init(_ child: Process.Spawn.Child) {
            self.init(id: child.id, grace: child.grace, group: child.group)
        }
    }
#endif

#if IO && !os(Windows)
    extension Process.Handle {

        public consuming func wait() async throws(Process.Error) -> Process.Status {
            let child = Process.Spawn.Child(id: id, grace: grace, group: group)
            return try await child.output(stdout: nil, stderr: nil, timeout: nil, on: try Process.Spawn._events(), clock: ContinuousClock()).status
        }
    }
#endif

#if !os(Windows)
    extension Process.Handle: Swift.Equatable {}
    extension Process.Handle: Swift.Hashable {}
#endif
