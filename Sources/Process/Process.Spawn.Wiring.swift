#if !os(Windows)

    internal import Kernel

    extension Process.Spawn {
        internal struct Wiring: ~Copyable {
            internal var input = ISO.`9945`.Kernel.Descriptor.invalid
            internal var output = ISO.`9945`.Kernel.Descriptor.invalid
            internal var diagnostics = ISO.`9945`.Kernel.Descriptor.invalid
            internal var feed = ISO.`9945`.Kernel.Descriptor.invalid
            internal var stdout = ISO.`9945`.Kernel.Descriptor.invalid
            internal var stderr = ISO.`9945`.Kernel.Descriptor.invalid
            internal var bytes: [UInt8]?
        }
    }

    extension Process.Spawn.Wiring {
        internal init(
            _ configuration: Process.Spawn.Configuration,
            collecting: Swift.Bool,
            interactive: Swift.Bool = false
        ) throws(Process.Error) {
            self.init()

            switch configuration.stdin {
            case .inherit: break
            case .stdout: throw .streamPolicyUnsupported

            case .pipe:
                guard interactive else { throw .streamPolicyUnsupported }
                let pipe = try Process.Spawn._makePipe()
                input = try Self.copy(pipe.read)
                feed = try Self.copy(pipe.write)

            case .null: input = try Self.open(try Self.nullDevice(), .read)
            case .descriptor(let lent): input = try Self.copy(lent.lent)
            case .file(let path, let mode): input = try Self.open(path, mode)

            case .bytes(let given):
                let pipe = try Process.Spawn._makePipe()
                let write = try Self.copy(pipe.write)
                #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
                    do throws(ISO.`9945`.Kernel.File.Control.Error) {
                        try ISO.`9945`.Kernel.Pipe.Signal.suppress(write)
                    } catch {
                        switch error {
                        case .handle(let failure): throw .capture(failure.code)
                        case .platform(let failure): throw .capture(failure.code)
                        }
                    }
                #endif
                input = try Self.copy(pipe.read)
                feed = write
                bytes = given
            }

            switch configuration.stdout {
            case .inherit: break
            case .bytes, .stdout: throw .streamPolicyUnsupported
            case .null: output = try Self.open(try Self.nullDevice(), .write)
            case .descriptor(let lent): output = try Self.copy(lent.lent)
            case .file(let path, let mode): output = try Self.open(path, mode)

            case .pipe:
                guard collecting else { throw .streamPolicyUnsupported }
                let pipe = try Process.Spawn._makePipe()
                output = try Self.copy(pipe.write)
                stdout = try Self.copy(pipe.read)
            }

            switch configuration.stderr {
            case .inherit: break
            case .bytes: throw .streamPolicyUnsupported
            case .null: diagnostics = try Self.open(try Self.nullDevice(), .write)
            case .descriptor(let lent): diagnostics = try Self.copy(lent.lent)
            case .file(let path, let mode): diagnostics = try Self.open(path, mode)

            case .pipe:
                guard collecting else { throw .streamPolicyUnsupported }
                let pipe = try Process.Spawn._makePipe()
                diagnostics = try Self.copy(pipe.write)
                stderr = try Self.copy(pipe.read)

            case .stdout:
                diagnostics = try output.isValid ? Self.copy(output) : Self.copy(Kernel.Descriptor.Lent.standardOutput)
            }
        }

        internal func wire(
            into actions: inout ISO.`9945`.Kernel.Process.Spawn.Actions
        ) throws(Process.Error) {
            do throws(ISO.`9945`.Kernel.Process.Error) {
                if input.isValid { try actions.add(dup2: input, to: .stdin) }
                if output.isValid { try actions.add(dup2: output, to: .stdout) }
                if diagnostics.isValid { try actions.add(dup2: diagnostics, to: .stderr) }
            } catch {
                throw .spawn(error)
            }
        }

        internal mutating func takeFeed() -> ISO.`9945`.Kernel.Descriptor {
            var taken = ISO.`9945`.Kernel.Descriptor.invalid
            swap(&taken, &feed)
            return taken
        }

        internal mutating func takeStdout() -> ISO.`9945`.Kernel.Descriptor {
            var taken = ISO.`9945`.Kernel.Descriptor.invalid
            swap(&taken, &stdout)
            return taken
        }

        internal mutating func takeStderr() -> ISO.`9945`.Kernel.Descriptor {
            var taken = ISO.`9945`.Kernel.Descriptor.invalid
            swap(&taken, &stderr)
            return taken
        }

        internal mutating func release() {
            input = .invalid
            output = .invalid
            diagnostics = .invalid
        }

        private static func copy(
            _ lent: ISO.`9945`.Kernel.Descriptor.Lent
        ) throws(Process.Error) -> ISO.`9945`.Kernel.Descriptor {
            do throws(ISO.`9945`.Kernel.Descriptor.Duplicate.Error) {
                return try ISO.`9945`.Kernel.Descriptor.Duplicate.duplicate(lent, minimum: 3)
            } catch {
                throw .capture(error.code)
            }
        }

        private static func copy(
            _ descriptor: borrowing ISO.`9945`.Kernel.Descriptor
        ) throws(Process.Error) -> ISO.`9945`.Kernel.Descriptor {
            try copy(ISO.`9945`.Kernel.Descriptor.Lent(descriptor))
        }

        private static func nullDevice() throws(Process.Error) -> Path::Path {
            do {
                return try Path::Path(validating: "/dev/null")
            } catch {
                preconditionFailure("the null device's path holds no NUL")
            }
        }

        private static func open(
            _ path: Path::Path,
            _ mode: Process.Stream.Mode
        ) throws(Process.Error) -> ISO.`9945`.Kernel.Descriptor {
            let access: ISO.`9945`.Kernel.File.Open.Mode
            var options: ISO.`9945`.Kernel.File.Open.Options = [.execClose]
            switch mode {
            case .read:
                access = .read

            case .write:
                access = .write
                options.formUnion([.create, .truncate])

            case .append:
                access = .write
                options.formUnion([.create, .append])
            }
            let opened: ISO.`9945`.Kernel.Descriptor
            do throws(ISO.`9945`.Kernel.File.Open.Error) {
                opened = try Kernel.File.Open.open(
                    path: path.view,
                    mode: access,
                    permissions: .init(rawValue: 0o666),
                    options: options
                )
            } catch {
                throw .open(error)
            }
            return try copy(opened)
        }
    }

#endif
