#if !os(Windows)
    public import Kernel

    extension Process {

        public final class Reader: Sendable {

            public let id: ISO.`9945`.Kernel.Process.ID

            private let child: Process.Spawn.Child

            private let descriptor: ISO.`9945`.Kernel.Descriptor

            internal init(
                _ child: Process.Spawn.Child,
                descriptor: consuming ISO.`9945`.Kernel.Descriptor
            ) {
                self.id = child.id
                self.child = child
                self.descriptor = descriptor
            }
        }
    }

    extension Process.Reader {

        public func read(upTo limit: UInt) throws(Process.Error) -> [UInt8] {
            var chunk = [UInt8](repeating: 0, count: Int(limit))
            do throws(ISO.`9945`.Kernel.IO.Read.Error) {
                let count = try chunk.withUnsafeMutableBufferPointer {
                    (raw: inout UnsafeMutableBufferPointer<UInt8>) throws(ISO.`9945`.Kernel.IO.Read.Error) -> Cardinal in
                    try unsafe Kernel.IO.Read.read(descriptor, into: UnsafeMutableRawBufferPointer(raw))
                }
                chunk.removeLast(chunk.count - Int(clamping: count))
                return chunk
            } catch {
                throw .capture(error.code)
            }
        }

        public func terminate() throws(Process.Error) {
            guard child.group == .inherited else { return child.signal(.kill) }
            do throws(ISO.`9945`.Kernel.Process.Error) {
                try Kernel.Process.Kill.kill(id, .kill)
            } catch {
                throw .spawn(error)
            }
        }

        public func wait() throws(Process.Error) -> Process.Status {
            try child.reap()
        }
    }

    extension Process.Spawn {

        public static func reading(_ configuration: Configuration) throws(Process.Error) -> Process.Reader {
            guard configuration.stdin == .inherit, configuration.stdout == .pipe, configuration.stderr == .inherit,
                configuration.timeout == nil, configuration.limit == nil
            else { throw .streamPolicyUnsupported }
            var actions = try _makeActions()
            let pipe = try _makePipe()
            do throws(ISO.`9945`.Kernel.Process.Error) {
                try actions.add(dup2: pipe.write, to: .stdout)
                try actions.add(close: .init(pipe.read))
            } catch {
                throw .spawn(error)
            }
            try _addChdir(&actions, cwd: configuration.directory)
            let pid = try _spawnWithActions(configuration, actions: &actions)
            return Process.Reader(Process.Spawn.Child(id: pid, configuration), descriptor: try _closeWriteEnd(pipe))
        }
    }
#endif
