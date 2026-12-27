#if !os(Windows)

    internal import Kernel
    internal import Synchronization

    extension Process.Spawn {
        internal final class Feed: Sendable {
            private let bytes: [UInt8]
            // SAFETY: the writing thread takes the pipe's end out of a `Sendable` class; no actor reaches a plain thread.
            private let descriptor: Mutex<ISO.`9945`.Kernel.Descriptor>
            // SAFETY: the writing thread records its failure and the caller reads it from another thread, without awaiting.
            private let failed = Mutex<Process.Error?>(nil)

            internal init(
                _ bytes: [UInt8],
                into descriptor: consuming ISO.`9945`.Kernel.Descriptor
            ) {
                self.bytes = bytes
                self.descriptor = Mutex(descriptor)
            }
        }
    }

    extension Process.Spawn.Feed {
        internal var failure: Process.Error? { failed.withLock { $0 } }

        internal func start(
            then done: @escaping @Sendable () -> Swift.Void = {}
        ) throws(Process.Error) -> ISO.`9945`.Kernel.Thread.Handle {
            do throws(ISO.`9945`.Kernel.Thread.Error) {
                return try Kernel.Thread.create {
                    self.write()
                    done()
                }
            } catch {
                switch error {
                case .create(let code), .attributes(let code), .stack(let code), .scheduling(let code),
                    .join(let code), .detach(let code), .keyCreate(let code), .keySet(let code):
                    throw .capture(code)
                }
            }
        }

        private func write() {
            do throws(ISO.`9945`.Kernel.Signal.Error) {
                _ = try ISO.`9945`.Kernel.Signal.Mask.change(.block, signals: .init(.pipe))
            } catch {
                fail(.capture(.EINVAL))
                return close()
            }
            descriptor.withLock { (descriptor: inout ISO.`9945`.Kernel.Descriptor) in
                do throws(ISO.`9945`.Kernel.IO.Write.Error) {
                    try bytes.withUnsafeBufferPointer { (buffer: UnsafeBufferPointer<UInt8>) throws(ISO.`9945`.Kernel.IO.Write.Error) in
                        try unsafe Kernel.IO.Write.all(descriptor, from: UnsafeRawBufferPointer(buffer))
                    }
                } catch .platform(let failure) {
                    if failure.code != .EPIPE { fail(.capture(failure.code)) }
                } catch {
                    fail(.capture(.EINVAL))
                }
            }
            close()
        }

        private func fail(_ error: Process.Error) {
            failed.withLock { $0 = error }
        }

        private func close() {
            descriptor.withLock { $0 = .invalid }
        }
    }

#endif
