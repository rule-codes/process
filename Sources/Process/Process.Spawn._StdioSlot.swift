#if os(Windows)

    internal import Path
    internal import Windows_Kernel_File
    internal import Windows_Kernel_Process
    internal import Windows_Kernel_Thread

    extension Process.Spawn {

        @usableFromInline
        internal static func _runWithCapture(
            _ configuration: Configuration
        ) throws(Process.Error) -> Process.Output {
            guard configuration.stdin == .inherit, configuration.limit == nil else {
                throw .streamPolicyUnsupported
            }

            if let timeout = configuration.timeout {
                return try capture(configuration, timeout: timeout)
            }

            switch (configuration.stdout, configuration.stderr) {
            case (.inherit, .inherit):
                return try _runWithoutPipes(configuration)

            case (.pipe, .inherit):
                return try _runWithStdoutPipe(configuration)

            case (.inherit, .pipe):
                return try _runWithStderrPipe(configuration)

            case (.pipe, .pipe):
                return try _runWithBothPipes(configuration)

            default:
                throw .streamPolicyUnsupported
            }
        }
    }

    extension Process.Spawn {

        @usableFromInline
        internal static func _runWithoutPipes(
            _ configuration: Configuration
        ) throws(Process.Error) -> Process.Output {
            let actions = try _makeActions()
            let job = try _makeJob(configuration)
            let result = try _spawnWithActions(configuration, actions: actions, job: job)
            let handle = Process.Handle(processInfo: consume result, job: consume job)
            let status = try handle.wait()
            return Process.Output(status: status)
        }

        @usableFromInline
        internal static func _runWithStdoutPipe(
            _ configuration: Configuration
        ) throws(Process.Error) -> Process.Output {
            var actions = try _makeActions()
            let stdoutPipe = try _makePipe()

            try _wireChildHandle(stdoutPipe.write, into: &actions, slot: .stdout)

            let job = try _makeJob(configuration)
            let result = try _spawnWithActions(configuration, actions: actions, job: job)
            let stdoutRead = try _closeWriteEnd(stdoutPipe)
            let captured = try _drainBytes(stdoutRead)
            let handle = Process.Handle(processInfo: consume result, job: consume job)
            let status = try handle.wait()
            return Process.Output(status: status, stdout: captured, stderr: nil)
        }

        @usableFromInline
        internal static func _runWithStderrPipe(
            _ configuration: Configuration
        ) throws(Process.Error) -> Process.Output {
            var actions = try _makeActions()
            let stderrPipe = try _makePipe()

            try _wireChildHandle(stderrPipe.write, into: &actions, slot: .stderr)

            let job = try _makeJob(configuration)
            let result = try _spawnWithActions(configuration, actions: actions, job: job)
            let stderrRead = try _closeWriteEnd(stderrPipe)
            let captured = try _drainBytes(stderrRead)
            let handle = Process.Handle(processInfo: consume result, job: consume job)
            let status = try handle.wait()
            return Process.Output(status: status, stdout: nil, stderr: captured)
        }

        @usableFromInline
        internal static func _runWithBothPipes(
            _ configuration: Configuration
        ) throws(Process.Error) -> Process.Output {
            var actions = try _makeActions()
            let stdoutPipe = try _makePipe()
            let stderrPipe = try _makePipe()

            try _wireChildHandle(stdoutPipe.write, into: &actions, slot: .stdout)
            try _wireChildHandle(stderrPipe.write, into: &actions, slot: .stderr)

            let job = try _makeJob(configuration)
            let result = try _spawnWithActions(configuration, actions: actions, job: job)
            let stdoutRead = try _closeWriteEnd(stdoutPipe)
            let stderrRead = try _closeWriteEnd(stderrPipe)

            let stderrDrain = _Drain()
            let stderrRaw = stderrRead._rawValue
            let drainThread: Microsoft.Windows32.Kernel.Thread.Handle
            do throws(Microsoft.Windows32.Kernel.Thread.Error) {
                drainThread = try Microsoft.Windows32.Kernel.Thread.create {
                    stderrDrain.result = Process.Spawn._drainRawHandle(stderrRaw)
                }
            } catch {
                switch error {
                case .create(let err), .index(let err), .join(let err), .description(let err), .priority(let err):
                    throw .capture(err.code)
                }
            }

            let stdoutResult = _drainRawHandle(stdoutRead._rawValue)
            do throws(Microsoft.Windows32.Kernel.Thread.Error) {
                try drainThread.join()
            } catch {

            }
            _ = consume stdoutRead
            _ = consume stderrRead

            let capturedStdout = try stdoutResult.get()
            let capturedStderr = try stderrDrain.result.get()

            let handle = Process.Handle(processInfo: consume result, job: consume job)
            let status = try handle.wait()
            return Process.Output(
                status: status,
                stdout: capturedStdout,
                stderr: capturedStderr
            )
        }
    }

    extension Process.Spawn {

        @usableFromInline
        internal enum _StdioSlot: Sendable { case stdout, stderr }
    }

    extension Process.Spawn {
        @usableFromInline
        internal static func _makeActions() throws(Process.Error)
            -> Microsoft.Windows32.Kernel.Process.Spawn.Actions
        {
            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                return try Microsoft.Windows32.Kernel.Process.Spawn.Actions()
            } catch {
                switch error {
                case .create(let code), .wait(let code):
                    throw .spawn(_processErrorFromCode(code))

                case .platform(let err):
                    throw .spawn(_processErrorFromCode(err.code))
                }
            }
        }

        @usableFromInline
        internal static func _makePipe() throws(Process.Error)
            -> Microsoft.Windows32.Kernel.Pipe.Descriptors
        {
            do throws(Microsoft.Windows32.Kernel.Pipe.Error) {
                return try Microsoft.Windows32.Kernel.Pipe.pipe()
            } catch {
                switch error {
                case .handle:
                    throw .capture(.ERROR_INVALID_HANDLE)

                case .platform(let e):
                    throw .capture(e.code)
                }
            }
        }

        @usableFromInline
        internal static func _wireChildHandle(
            _ descriptor: borrowing Microsoft.Windows32.Kernel.Descriptor,
            into actions: inout Microsoft.Windows32.Kernel.Process.Spawn.Actions,
            slot: _StdioSlot
        ) throws(Process.Error) {
            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                try actions.markHandleInheritable(descriptor)
                switch slot {
                case .stdout: actions.setStdout(descriptor)
                case .stderr: actions.setStderr(descriptor)
                }
            } catch {
                switch error {
                case .create(let code), .wait(let code):
                    throw .spawn(_processErrorFromCode(code))

                case .platform(let err):
                    throw .spawn(_processErrorFromCode(err.code))
                }
            }
        }

        internal static func _makeJob(
            _ configuration: Configuration
        ) throws(Process.Error) -> Microsoft.Windows32.Kernel.Process.Job? {
            guard configuration.group == .own else { return nil }
            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                let job = try Microsoft.Windows32.Kernel.Process.Job()
                try job.limit(.killOnClose)
                return job
            } catch {
                throw .spawn(error)
            }
        }

        @usableFromInline
        internal static func _spawnWithActions(
            _ configuration: Configuration,
            actions: borrowing Microsoft.Windows32.Kernel.Process.Spawn.Actions,
            deadline: Deadline? = nil,
            job owned: borrowing Microsoft.Windows32.Kernel.Process.Job? = nil
        ) throws(Process.Error) -> Microsoft.Windows32.Kernel.Process.Spawn.Result {
            guard configuration.name == nil, configuration.changes.isEmpty, !configuration.session,
                configuration.lookup == .caller,
                configuration.bytes.arguments.allSatisfy({ Swift.String(validating: $0, as: UTF8.self) != nil }),
                configuration.bytes.environment?.values.allSatisfy({ Swift.String(validating: $0, as: UTF8.self) != nil })
                    ?? true
            else { throw .platformUnsupported }

            var options = configuration.windows
            if configuration.group == .own { options.newGroup = true }

            var commandLineString = _quoteWindowsCommandLineArgument(configuration.executable)
            for arg in configuration.arguments {
                commandLineString += " " + _quoteWindowsCommandLineArgument(arg)
            }
            var commandLineUnits: [UInt16] = Array(commandLineString.utf16)
            commandLineUnits.append(0)

            let envBlock: [UInt16]? = _flattenWideEnvironment(configuration.environment)

            let cwdUnits: [UInt16]? = configuration.directory.map { dir in
                var units = Array(dir.string.utf16)
                units.append(0)
                return units
            }

            let resolvedExecutable = try Executable.resolve(configuration.executable)
            var executableUnits = Array(resolvedExecutable.utf16)
            executableUnits.append(0)

            var spawnedResult: Microsoft.Windows32.Kernel.Process.Spawn.Result?

            do throws(Microsoft.Windows32.Kernel.Process.Error) {

                try executableUnits.withUnsafeBufferPointer {
                    (
                        exePtr: UnsafeBufferPointer<UInt16>
                    ) throws(Microsoft.Windows32.Kernel.Process.Error)
                    in
                    try commandLineUnits.withUnsafeMutableBufferPointer {
                        (
                            cmdPtr: inout UnsafeMutableBufferPointer<UInt16>
                        ) throws(Microsoft.Windows32.Kernel.Process.Error) in
                        unsafe try _withOptionalWideBuffer(cwdUnits) {
                            (
                                cwdPtr: UnsafePointer<UInt16>?
                            ) throws(Microsoft.Windows32.Kernel.Process.Error) in
                            unsafe try _withOptionalWideBuffer(envBlock) {
                                (
                                    envPtr: UnsafePointer<UInt16>?
                                ) throws(Microsoft.Windows32.Kernel.Process.Error) in
                                guard let commandLine = cmdPtr.baseAddress else {
                                    preconditionFailure("command line buffer is non-empty (NUL-terminated)")
                                }
                                if let deadline {
                                    try deadline.job {
                                        (
                                            job: borrowing Microsoft.Windows32.Kernel.Process.Job
                                        )
                                            throws(Microsoft.Windows32.Kernel.Process.Error) in
                                        spawnedResult = try unsafe Microsoft.Windows32.Kernel.Process.Spawn.spawn(
                                            executable: exePtr.baseAddress,
                                            commandLine: commandLine,
                                            environment: envPtr.map { unsafe UnsafeMutableRawPointer(mutating: $0) },
                                            workingDirectory: cwdPtr,
                                            actions: actions,
                                            options: options,
                                            job: job
                                        )
                                    }
                                } else {
                                    switch owned {
                                    case .some(let job):
                                        spawnedResult = try unsafe Microsoft.Windows32.Kernel.Process.Spawn.spawn(
                                            executable: exePtr.baseAddress,
                                            commandLine: commandLine,
                                            environment: envPtr.map { unsafe UnsafeMutableRawPointer(mutating: $0) },
                                            workingDirectory: cwdPtr,
                                            actions: actions,
                                            options: options,
                                            job: job
                                        )

                                    case .none:
                                        spawnedResult = try unsafe Microsoft.Windows32.Kernel.Process.Spawn.spawn(
                                            executable: exePtr.baseAddress,
                                            commandLine: commandLine,
                                            environment: envPtr.map { unsafe UnsafeMutableRawPointer(mutating: $0) },
                                            workingDirectory: cwdPtr,
                                            actions: actions,
                                            options: options
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            } catch {
                switch error {
                case .create(let code), .wait(let code):
                    throw .spawn(_processErrorFromCode(code))

                case .platform(let err):
                    throw .spawn(_processErrorFromCode(err.code))
                }
            }

            guard let result = consume spawnedResult else {

                preconditionFailure(
                    "Microsoft.Windows32.Kernel.Process.Spawn.spawn produced neither a result nor a thrown error"
                )
            }
            do throws(Process.Error) {
                try deadline?.start()
            } catch {
                let failure = error
                deadline?.cancel()
                let handle = Process.Handle(processInfo: consume result)
                do throws(Process.Error) {
                    _ = try handle.wait()
                } catch {}
                throw failure
            }
            return result
        }

        internal static func _withOptionalWideBuffer<R>(
            _ array: [UInt16]?,
            _ body: (UnsafePointer<UInt16>?) throws(Microsoft.Windows32.Kernel.Process.Error) -> R
        ) throws(Microsoft.Windows32.Kernel.Process.Error) -> R {
            guard let array else {
                return try body(nil)
            }
            return try array.withUnsafeBufferPointer {
                (
                    buffer: UnsafeBufferPointer<UInt16>
                ) throws(Microsoft.Windows32.Kernel.Process.Error) -> R
                in
                unsafe try body(buffer.baseAddress)
            }
        }

        @usableFromInline
        internal static func _closeWriteEnd(
            _ pipe: consuming Microsoft.Windows32.Kernel.Pipe.Descriptors
        ) throws(Process.Error) -> Microsoft.Windows32.Kernel.Descriptor {

            let pair = consume pipe.underlying
            let read = pair.first

            _ = pair.second
            return read
        }

        @usableFromInline
        internal static func _drainBytes(
            _ descriptor: consuming Microsoft.Windows32.Kernel.Descriptor
        ) throws(Process.Error) -> [UInt8] {
            let drained = _drainRawHandle(descriptor._rawValue)
            _ = consume descriptor
            return try drained.get()
        }

        @usableFromInline
        internal static func _drainRawHandle(
            _ rawValue: UInt
        ) -> Result<[UInt8], Process.Error> {
            var buffer: [UInt8] = []
            var chunk = [UInt8](repeating: 0, count: 4096)

            while true {
                let outcome: Result<Int, Microsoft.Windows32.Kernel.IO.Read.Error>
                do throws(Microsoft.Windows32.Kernel.IO.Read.Error) {
                    var elements = chunk.mutableSpan
                    var destination = elements.mutableBytes
                    let count = try Microsoft.Windows32.Kernel.IO.Read.pipe(rawValue: rawValue, into: &destination)
                    outcome = .success(Int(clamping: count))
                } catch {
                    outcome = .failure(error)
                }
                let bytesRead: Int
                switch outcome {
                case .success(let count):
                    bytesRead = count

                case .failure(let error):
                    switch error {
                    case .handle:
                        return .failure(.capture(.ERROR_INVALID_HANDLE))

                    case .blocking, .platform:
                        return .failure(.capture(error.code))
                    }
                }
                if bytesRead == 0 { break }
                buffer.append(contentsOf: chunk.prefix(bytesRead))
            }

            return .success(buffer)
        }

        internal static func _flattenWideEnvironment(
            _ environment: [Swift.String: Swift.String]?
        ) -> [UInt16]? {
            guard let environment else { return nil }
            var block: [UInt16] = []
            for key in environment.keys.sorted() {
                let value = environment[key] ?? ""
                let entry = "\(key)=\(value)"
                block.append(contentsOf: entry.utf16)
                block.append(0)
            }
            block.append(0)
            return block
        }

        @usableFromInline
        internal static func _processErrorFromCode(
            _ code: Error::Error.Code
        ) -> Microsoft.Windows32.Kernel.Process.Error {
            .create(code)
        }
    }

#endif

extension Process.Spawn {

    @usableFromInline
    internal static func _quoteWindowsCommandLineArgument(_ argument: Swift.String) -> Swift.String {
        let needsQuoting =
            argument.isEmpty
            || argument.contains(where: {
                $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\u{0B}" || $0 == "\""
            })
        guard needsQuoting else {
            return argument
        }

        var quoted: Swift.String = "\""
        var backslashRun = 0
        for character in argument {
            if character == "\\" {
                backslashRun += 1
                continue
            }
            if character == "\"" {

                quoted += Swift.String(repeating: "\\", count: backslashRun * 2 + 1)
                quoted += "\""
                backslashRun = 0
                continue
            }
            if backslashRun > 0 {

                quoted += Swift.String(repeating: "\\", count: backslashRun)
                backslashRun = 0
            }
            quoted.append(character)
        }

        quoted += Swift.String(repeating: "\\", count: backslashRun * 2)
        quoted += "\""
        return quoted
    }
}
