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

#if os(Windows)
    internal import Path
    internal import Windows_Kernel_File
    internal import Windows_Kernel_Process

    extension Process.Spawn {
        internal struct Wiring: ~Copyable {
            private var childInput: Microsoft.Windows32.Kernel.Descriptor?
            private var childOutput: Microsoft.Windows32.Kernel.Descriptor?
            private var childErrors: Microsoft.Windows32.Kernel.Descriptor?
            internal var input: Microsoft.Windows32.Kernel.Descriptor?
            internal var stdout: Microsoft.Windows32.Kernel.Descriptor?
            internal var stderr: Microsoft.Windows32.Kernel.Descriptor?
            internal var bytes: [UInt8]?
        }
    }

    extension Process.Spawn.Wiring {
        internal init(
            _ configuration: Process.Spawn.Configuration,
            collecting: Swift.Bool,
            interactive: Swift.Bool = false,
            overlapped: Swift.Bool = false
        ) throws(Process.Error) {
            self.init()

            switch configuration.stdin {
            case .inherit: break
            case .stdout: throw .streamPolicyUnsupported

            case .pipe:
                guard interactive else { throw .streamPolicyUnsupported }
                try Self.pipe(.write, overlapped: overlapped, parent: &input, child: &childInput)

            case .bytes(let given):
                guard overlapped else { throw .streamPolicyUnsupported }
                try Self.pipe(.write, overlapped: true, parent: &input, child: &childInput)
                bytes = given

            case .null: childInput = try Self.open(try Self.nullDevice(), .read)
            case .descriptor(let lent): childInput = try Self.copy(lent.lent)
            case .file(let path, let mode): childInput = try Self.open(path, mode)
            }

            switch configuration.stdout {
            case .inherit: break
            case .bytes, .stdout: throw .streamPolicyUnsupported
            case .null: childOutput = try Self.open(try Self.nullDevice(), .write)
            case .descriptor(let lent): childOutput = try Self.copy(lent.lent)
            case .file(let path, let mode): childOutput = try Self.open(path, mode)

            case .pipe:
                guard collecting else { throw .streamPolicyUnsupported }
                try Self.pipe(.read, overlapped: overlapped, parent: &stdout, child: &childOutput)
            }

            switch configuration.stderr {
            case .inherit: break
            case .bytes: throw .streamPolicyUnsupported
            case .null: childErrors = try Self.open(try Self.nullDevice(), .write)
            case .descriptor(let lent): childErrors = try Self.copy(lent.lent)
            case .file(let path, let mode): childErrors = try Self.open(path, mode)

            case .pipe:
                guard collecting else { throw .streamPolicyUnsupported }
                try Self.pipe(.read, overlapped: overlapped, parent: &stderr, child: &childErrors)

            case .stdout:
                if childOutput == nil {
                    childErrors = try Self.standard(.output)
                } else if let output = childOutput.take() {
                    childErrors = try Self.copy(output._rawValue)
                    childOutput = consume output
                }
            }

            let redirected = childInput != nil || childOutput != nil || childErrors != nil
            guard redirected else { return }
            if childInput == nil { childInput = try Self.standard(.input) }
            if childOutput == nil { childOutput = try Self.standard(.output) }
            if childErrors == nil { childErrors = try Self.standard(.error) }
        }

        internal mutating func wire(
            into actions: inout Microsoft.Windows32.Kernel.Process.Spawn.Actions
        ) throws(Process.Error) {
            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                if let descriptor = childInput.take() {
                    try actions.markHandleInheritable(descriptor)
                    actions.setStdin(descriptor)
                    childInput = consume descriptor
                }
                if let descriptor = childOutput.take() {
                    try actions.markHandleInheritable(descriptor)
                    actions.setStdout(descriptor)
                    childOutput = consume descriptor
                }
                if let descriptor = childErrors.take() {
                    try actions.markHandleInheritable(descriptor)
                    actions.setStderr(descriptor)
                    childErrors = consume descriptor
                }
            } catch {
                throw .spawn(error)
            }
        }

        internal mutating func release() {
            childInput = nil
            childOutput = nil
            childErrors = nil
        }

        private static func pipe(
            _ end: Microsoft.Windows32.Kernel.Pipe.End,
            overlapped: Swift.Bool,
            parent: inout Microsoft.Windows32.Kernel.Descriptor?,
            child: inout Microsoft.Windows32.Kernel.Descriptor?
        ) throws(Process.Error) {
            let made: Microsoft.Windows32.Kernel.Pipe.Descriptors
            do throws(Microsoft.Windows32.Kernel.Pipe.Error) {
                made =
                    try overlapped
                    ? Microsoft.Windows32.Kernel.Pipe.overlapped(end)
                    : Microsoft.Windows32.Kernel.Pipe.pipe()
            } catch {
                switch error {
                case .handle: throw .capture(.ERROR_INVALID_HANDLE)
                case .platform(let failure): throw .capture(failure.code)
                }
            }
            let pair = consume made.underlying
            let read = pair.first
            let write = pair.second
            switch end {
            case .read:
                parent = consume read
                child = consume write

            case .write:
                child = consume read
                parent = consume write
            }
        }

        private static func copy(
            _ lent: UInt
        ) throws(Process.Error) -> Microsoft.Windows32.Kernel.Descriptor {
            do throws(Microsoft.Windows32.Kernel.Descriptor.Duplicate.Error) {
                return try Microsoft.Windows32.Kernel.Descriptor.Duplicate.duplicate(rawValue: lent)
            } catch {
                throw duplication(error)
            }
        }

        private static func standard(
            _ stream: Microsoft.Windows32.Kernel.Descriptor.Standard
        ) throws(Process.Error) -> Microsoft.Windows32.Kernel.Descriptor? {
            do throws(Microsoft.Windows32.Kernel.Descriptor.Duplicate.Error) {
                return try Microsoft.Windows32.Kernel.Descriptor.Duplicate.standard(stream)
            } catch {
                throw duplication(error)
            }
        }

        private static func duplication(
            _ error: Microsoft.Windows32.Kernel.Descriptor.Duplicate.Error
        ) -> Process.Error {
            switch error {
            case .handle: .capture(.ERROR_INVALID_HANDLE)
            case .tooManyOpen: .capture(.ERROR_TOO_MANY_OPEN_FILES)
            case .platform(let failure): .capture(failure.code)
            }
        }

        private static func nullDevice() throws(Process.Error) -> Path::Path {
            do {
                return try Path::Path(validating: "NUL")
            } catch {
                preconditionFailure("the null device's name holds no NUL byte")
            }
        }

        private static func open(
            _ path: Path::Path,
            _ mode: Process.Stream.Mode
        ) throws(Process.Error) -> Microsoft.Windows32.Kernel.Descriptor {
            let access: Microsoft.Windows32.Kernel.File.Open.Mode
            var options: Microsoft.Windows32.Kernel.File.Open.Options = []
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
            do throws(Microsoft.Windows32.Kernel.File.Open.Error) {
                return try Microsoft.Windows32.Kernel.File.Open.open(path: path, mode: access, options: options)
            } catch {
                throw .open(error)
            }
        }
    }
#endif
