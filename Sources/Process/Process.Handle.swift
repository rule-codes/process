#if !os(Windows)
    public import Kernel
#endif

#if os(Windows)
    public import Windows_Kernel_Process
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

            @usableFromInline
            internal var _job: Microsoft.Windows32.Kernel.Process.Job?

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
            internal init(
                processInfo: consuming Microsoft.Windows32.Kernel.Process.Spawn.Result,
                job: consuming Microsoft.Windows32.Kernel.Process.Job? = nil
            ) {

                self.id = processInfo.processID
                self._spawnResult = consume processInfo
                self._job = consume job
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

#if IO && os(Windows)
    extension Process.Handle {

        public consuming func wait() async throws(Process.Error) -> Process.Status {
            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                _ = try await awaitExit()
            } catch {
                throw .wait(error)
            }
            guard !Task.isCancelled else { throw .cancelled }
            return try status()
        }
    }
#endif

#if os(Windows)
    extension Process.Handle {
        #if IO
            internal borrowing func awaitExit() async throws(Microsoft.Windows32.Kernel.Process.Error) -> Swift.Bool {
                try await Microsoft.Windows32.Kernel.Process.exited(_spawnResult.processHandle)
            }
        #endif

        internal borrowing func status() throws(Process.Error) -> Process.Status {
            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                let code = try Microsoft.Windows32.Kernel.Process.Exit.code(of: _spawnResult.processHandle)
                return .exited(code: Int32(bitPattern: code))
            } catch {
                throw .wait(error)
            }
        }

        public borrowing func resume() throws(Process.Error) {
            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                try Microsoft.Windows32.Kernel.Process.resume(_spawnResult.threadHandle)
            } catch {
                throw .spawn(error)
            }
        }

        public borrowing func exited(within limit: Swift.Duration) throws(Process.Error) -> Swift.Bool {
            let (seconds, attoseconds) = Swift.max(limit, .zero).components
            let milliseconds =
                seconds < Int64(UInt32.max / 1000) - 1
                ? UInt32(seconds * 1000 + attoseconds / 1_000_000_000_000_000) : UInt32.max - 1
            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                return try Microsoft.Windows32.Kernel.Process.wait(_spawnResult.processHandle, milliseconds: milliseconds)
            } catch {
                throw .wait(error)
            }
        }

        public borrowing func terminate(code: UInt32) throws(Process.Error) {
            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                switch _job {
                case .some(let job): try job.terminate(code: code)
                case .none: try Microsoft.Windows32.Kernel.Process.terminate(_spawnResult.processHandle, code: code)
                }
            } catch {
                throw .wait(error)
            }
        }

        public borrowing func signal(_ signal: Process.Spawn.Ending.Signal) throws(Process.Error) {
            switch signal {
            case .close: _ = Microsoft.Windows32.Kernel.Process.close(windowsOf: id)

            case .interrupt:
                do throws(Microsoft.Windows32.Kernel.Process.Error) {
                    try Microsoft.Windows32.Kernel.Process.interrupt(group: id)
                } catch {
                    throw .wait(error)
                }
            }
        }

        public consuming func end(
            _ ending: Process.Spawn.Ending,
            code: UInt32 = 1
        ) throws(Process.Error) -> Process.Status {
            for step in ending.steps {
                if let signal = step.signal {
                    do throws(Process.Error) {
                        try self.signal(signal)
                    } catch {}
                }
                if try exited(within: step.wait) { break }
            }
            if try !exited(within: .zero) { try terminate(code: code) }
            return try wait()
        }
    }
#endif
