#if IO
    #if os(Windows)
        internal import Windows_Kernel_Process
    #else
        public import Kernel
    #endif
    internal import Synchronization

    extension Process.Child {

        public final class Control: Sendable {

            #if os(Windows)
                private let handle: Process.Handle

                private let group: Process.Spawn.Group
            #else
                private let child: Process.Spawn.Child
            #endif

            // SAFETY: a signal is sent from any thread and must not reach a process id that was reaped and given to another process.
            private let reaped = Mutex(false)

            #if os(Windows)
                internal init(_ handle: consuming Process.Handle, group: Process.Spawn.Group) {
                    self.handle = handle
                    self.group = group
                }
            #else
                internal init(_ child: Process.Spawn.Child) {
                    self.child = child
                }
            #endif
        }
    }

    #if !os(Windows)
        extension Process.Child.Control {

            @discardableResult
            public func signal(_ number: Kernel.Signal.Number) throws(Process.Error) -> Swift.Bool {
                try reaped.withLock { (reaped: inout Swift.Bool) throws(Process.Error) -> Swift.Bool in
                    guard !reaped else { return false }
                    do throws(ISO.`9945`.Kernel.Process.Error) {
                        try Kernel.Process.Kill.kill(child.id, number)
                    } catch {
                        throw .spawn(error)
                    }
                    return true
                }
            }

            @discardableResult
            public func signal(group number: Kernel.Signal.Number) throws(Process.Error) -> Swift.Bool {
                try reaped.withLock { (reaped: inout Swift.Bool) throws(Process.Error) -> Swift.Bool in
                    guard !reaped, child.group == .own else { return false }
                    do throws(ISO.`9945`.Kernel.Signal.Error) {
                        try Kernel.Signal.Send.to(number, group: .init(_unchecked: Int32(child.id)))
                    } catch {
                        switch error {
                        case .send(let code), .set(let code), .mask(let code), .action(let code): throw .capture(code)
                        case .interrupted: return false
                        }
                    }
                    return true
                }
            }

            internal func end(_ number: Kernel.Signal.Number) {
                reaped.withLock { reaped in
                    guard !reaped else { return }
                    child.signal(number)
                }
            }

            internal func reap() throws(Process.Error) -> Process.Status {
                try reaped.withLock { (reaped: inout Swift.Bool) throws(Process.Error) -> Process.Status in
                    reaped = true
                    return try child.reap()
                }
            }
        }
    #else
        extension Process.Child.Control {

            @discardableResult
            public func signal(_ signal: Process.Spawn.Ending.Signal) throws(Process.Error) -> Swift.Bool {
                try reaped.withLock { (reaped: inout Swift.Bool) throws(Process.Error) -> Swift.Bool in
                    guard !reaped else { return false }
                    switch signal {
                    case .close:
                        return Microsoft.Windows32.Kernel.Process.close(windowsOf: handle.id) > .zero

                    case .interrupt:
                        guard group == .own else { return false }
                        do throws(Process.Error) {
                            try handle.signal(.interrupt)
                        } catch {
                            guard try handle.exited(within: .zero) else { throw error }
                            return false
                        }
                        return true
                    }
                }
            }

            @discardableResult
            public func terminate(code: Swift.UInt32 = 1) throws(Process.Error) -> Swift.Bool {
                try reaped.withLock { (reaped: inout Swift.Bool) throws(Process.Error) -> Swift.Bool in
                    guard !reaped else { return false }
                    do throws(Process.Error) {
                        try handle.terminate(code: code)
                    } catch {
                        guard try handle.exited(within: .zero) else { throw error }
                        return false
                    }
                    return true
                }
            }

            internal func end(_ signal: Process.Spawn.Ending.Signal) -> Swift.Bool {
                do throws(Process.Error) {
                    return try self.signal(signal)
                } catch {
                    return false
                }
            }

            internal func kill() {
                do throws(Process.Error) {
                    try terminate()
                } catch {

                }
            }

            internal var ended: Swift.Bool {
                do throws(Process.Error) {
                    return try handle.exited(within: .zero)
                } catch {
                    return false
                }
            }

            internal func exited() async throws(Process.Error) {
                do throws(Microsoft.Windows32.Kernel.Process.Error) {
                    _ = try await handle.awaitExit()
                } catch {
                    throw .wait(error)
                }
                guard !Task.isCancelled else { throw .cancelled }
            }

            internal func reap() throws(Process.Error) -> Process.Status {
                try reaped.withLock { (reaped: inout Swift.Bool) throws(Process.Error) -> Process.Status in
                    reaped = true
                    if group == .own {
                        do throws(Process.Error) {
                            try handle.terminate(code: 1)
                        } catch {

                        }
                    }
                    return try handle.status()
                }
            }
        }
    #endif
#endif
