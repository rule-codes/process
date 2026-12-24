#if IO && !os(Windows)
    public import Kernel
    internal import Synchronization

    extension Process.Child {

        public final class Control: Sendable {

            private let child: Process.Spawn.Child

            // SAFETY: a signal is sent from any thread and must not reach a process id that was reaped and given to another process.
            private let reaped = Mutex(false)

            internal init(_ child: Process.Spawn.Child) {
                self.child = child
            }
        }
    }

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
#endif
