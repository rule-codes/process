internal import ISO_9899_String

#if !os(Windows)
    internal import Path
    internal import Kernel
#else
    internal import Windows_Kernel_Process
#endif

extension Process {

    @frozen public enum Spawn: Sendable {}
}

extension Process.Spawn {

    public static func spawn(
        _ configuration: Configuration
    ) throws(Process.Error) -> Process.Handle {
        try _checkSpawnSupports(configuration)

        #if !os(Windows)

            var actions = try _makeActions()
            let pid = try _spawnWithActions(configuration, actions: &actions)

            return Process.Handle(Child(id: pid, configuration))
        #else

            let actions: Microsoft.Windows32.Kernel.Process.Spawn.Actions
            do throws(Microsoft.Windows32.Kernel.Process.Error) {
                actions = try Microsoft.Windows32.Kernel.Process.Spawn.Actions()
            } catch {
                switch error {
                case .create(let code), .wait(let code):
                    throw .spawn(.create(code))

                case .platform(let err):
                    throw .spawn(.create(err.code))
                }
            }
            let result = try _spawnWithActions(configuration, actions: actions)
            return Process.Handle(processInfo: consume result)
        #endif
    }

    public static func run(
        _ configuration: Configuration
    ) throws(Process.Error) -> Process.Output {

        if configuration.stdin == .inherit
            && configuration.stdout == .inherit
            && configuration.stderr == .inherit
            && configuration.directory == nil
            && configuration.timeout == nil
        {
            let handle = try spawn(configuration)
            let status = try handle.wait()
            return Process.Output(status: status)
        }

        return try _runWithCapture(configuration)
    }
}

extension Process.Spawn {
    internal static func _checkSpawnSupports(
        _ configuration: Configuration
    ) throws(Process.Error) {
        switch configuration.stdin {
        case .inherit: break
        case .pipe: throw .streamPolicyUnsupported
        }
        switch configuration.stdout {
        case .inherit: break
        case .pipe: throw .streamPolicyUnsupported
        }
        switch configuration.stderr {
        case .inherit: break
        case .pipe: throw .streamPolicyUnsupported
        }
        if configuration.directory != nil {
            throw .streamPolicyUnsupported
        }
    }

    #if !os(Windows)
        internal static func _spawnVector(
            _ configuration: Configuration
        ) throws(Process.Error) -> [Swift.String] {
            let resolved = try Executable.resolve(configuration.executable)
            return [resolved, configuration.executable] + configuration.arguments
        }
        internal static func _spawnVectorIndex(_ index: Int) -> Int {
            index == 0 ? 0 : index - 1
        }
    #endif
    internal static func _flattenEnvironment(
        _ environment: [Swift.String: Swift.String]?
    ) -> [Swift.String] {
        guard let environment else {
            return _inheritedEnvironment()
        }
        return environment.keys.sorted().map { key in
            "\(key)=\(environment[key] ?? "")"
        }
    }
    internal static func _inheritedEnvironment() -> [Swift.String] {
        var result: [Swift.String] = []
        #if os(Windows)
            guard var iterator = Kernel.Environment.entries() else {
                return result
            }
        #else
            var iterator = Kernel.Environment.entries()
        #endif
        while let entry = iterator.next() {
            #if os(Windows)
                result.append("\(Swift.String(entry.name))=\(Swift.String(entry.value))")
            #else
                let name: Swift.String
                let value: Swift.String
                do throws(UTF8.ValidationError) {
                    name = try Swift.String(entry.name)
                    value = try Swift.String(entry.value)
                } catch {
                    continue
                }
                result.append("\(name)=\(value)")
            #endif
        }
        return result
    }
}

extension Process.Spawn.Executable {

    @usableFromInline
    internal static func _environmentValue(_ name: Swift.String) -> Swift.String? {
        #if os(Windows)
            guard var iterator = Kernel.Environment.entries() else {
                return nil
            }
        #else
            var iterator = Kernel.Environment.entries()
        #endif
        while let entry = iterator.next() {
            do throws(UTF8.ValidationError) {
                guard _environmentNamesMatch(try Swift.String(entry.name)[...], name) else { continue }
                return try Swift.String(entry.value)
            } catch {
                continue
            }
        }
        return nil
    }
}

#if os(Windows)
    extension Process.Output {
        internal init(_ status: Process.Status, stdout: [UInt8]? = nil, stderr: [UInt8]? = nil) {
            self.init(status: status, stdout: stdout, stderr: stderr, expired: status == .signaled(signal: 9))
        }
    }

    extension Process.Spawn {
        internal static func capture(
            _ configuration: Configuration,
            timeout: Swift.Duration,
            hooks: Capture.Hooks = .init()
        ) throws(Process.Error) -> Process.Output {
            switch (configuration.stdout, configuration.stderr) {
            case (.inherit, .inherit):
                let actions = try _makeActions()
                let deadline = try Deadline(timeout: timeout, termination: hooks.termination)
                let result = try _spawnWithActions(
                    configuration,
                    actions: actions,
                    deadline: deadline
                )
                var capture = Capture(result: consume result, deadline: deadline, hooks: hooks)
                defer { capture.cancel() }
                return Process.Output(try capture.finish())

            case (.pipe, .inherit):
                var actions = try _makeActions()
                let pipe = try _makePipe()
                try _wireChildHandle(pipe.write, into: &actions, slot: .stdout)
                let deadline = try Deadline(timeout: timeout, termination: hooks.termination)
                let result = try _spawnWithActions(
                    configuration,
                    actions: actions,
                    deadline: deadline
                )
                var capture = Capture(result: consume result, deadline: deadline, hooks: hooks)
                defer { capture.cancel() }
                let output = try capture.read(try _closeWriteEnd(pipe), stream: .stdout)
                return Process.Output(try capture.finish(), stdout: output)

            case (.inherit, .pipe):
                var actions = try _makeActions()
                let pipe = try _makePipe()
                try _wireChildHandle(pipe.write, into: &actions, slot: .stderr)
                let deadline = try Deadline(timeout: timeout, termination: hooks.termination)
                let result = try _spawnWithActions(
                    configuration,
                    actions: actions,
                    deadline: deadline
                )
                var capture = Capture(result: consume result, deadline: deadline, hooks: hooks)
                defer { capture.cancel() }
                let output = try capture.read(try _closeWriteEnd(pipe), stream: .stderr)
                return Process.Output(try capture.finish(), stderr: output)

            case (.pipe, .pipe):
                var actions = try _makeActions()
                let outputPipe = try _makePipe()
                let errorPipe = try _makePipe()
                try _wireChildHandle(outputPipe.write, into: &actions, slot: .stdout)
                try _wireChildHandle(errorPipe.write, into: &actions, slot: .stderr)
                let deadline = try Deadline(timeout: timeout, termination: hooks.termination)
                let result = try _spawnWithActions(
                    configuration,
                    actions: actions,
                    deadline: deadline
                )
                var capture = Capture(result: consume result, deadline: deadline, hooks: hooks)
                defer { capture.cancel() }
                let output = try _closeWriteEnd(outputPipe)
                let error = try _closeWriteEnd(errorPipe)
                try capture.start(consume error)
                let captured = try capture.read(output, stream: .stdout)
                let errors = try capture.collect()
                return Process.Output(
                    try capture.finish(),
                    stdout: captured,
                    stderr: errors
                )
            }
        }
    }
#endif

#if !os(Windows)

    internal import Path
    internal import Kernel
    internal import Kernel_Event
    internal import POSIX_Kernel_File
    internal import Synchronization
    @_spi(Syscall) internal import ISO_9945_Kernel_Poll

    extension Process.Spawn {
        internal static func _runWithCapture(
            _ configuration: Configuration
        ) throws(Process.Error) -> Process.Output {
            if configuration.stdin == .pipe {
                throw .streamPolicyUnsupported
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
            }
        }
    }

    extension Process.Spawn {
        internal static func _runWithoutPipes(
            _ configuration: Configuration
        ) throws(Process.Error) -> Process.Output {
            var actions = try _makeActions()
            try _addChdir(&actions, cwd: configuration.directory)

            let pid = try _spawnWithActions(configuration, actions: &actions)
            let child = Child(id: pid, configuration)
            let watchdog = try _armWatchdog(child, timeout: configuration.timeout)
            let (status, expired) = try _settle(child, watchdog)
            return Process.Output(status: status, expired: expired)
        }
        internal static func _runWithStdoutPipe(
            _ configuration: Configuration
        ) throws(Process.Error) -> Process.Output {
            var actions = try _makeActions()
            let stdoutPipe = try _makePipe()

            do throws(ISO.`9945`.Kernel.Process.Error) {
                try actions.add(dup2: stdoutPipe.write, to: .stdout)
                try actions.add(close: .init(stdoutPipe.read))
            } catch {
                throw .spawn(error)
            }

            try _addChdir(&actions, cwd: configuration.directory)

            let pid = try _spawnWithActions(configuration, actions: &actions)
            let stdoutRead = try _closeWriteEnd(stdoutPipe)
            let child = Child(id: pid, configuration)
            let watchdog = try _armWatchdog(child, timeout: configuration.timeout)

            let captured: [UInt8]
            do throws(Process.Error) {
                captured = try _drainBytes(stdoutRead)
            } catch {
                _abandon(child, watchdog)
                throw error
            }

            let (status, expired) = try _settle(child, watchdog)
            return Process.Output(status: status, stdout: captured, expired: expired)
        }
        internal static func _runWithStderrPipe(
            _ configuration: Configuration
        ) throws(Process.Error) -> Process.Output {
            var actions = try _makeActions()
            let stderrPipe = try _makePipe()

            do throws(ISO.`9945`.Kernel.Process.Error) {
                try actions.add(dup2: stderrPipe.write, to: .stderr)
                try actions.add(close: .init(stderrPipe.read))
            } catch {
                throw .spawn(error)
            }

            try _addChdir(&actions, cwd: configuration.directory)

            let pid = try _spawnWithActions(configuration, actions: &actions)
            let stderrRead = try _closeWriteEnd(stderrPipe)
            let child = Child(id: pid, configuration)
            let watchdog = try _armWatchdog(child, timeout: configuration.timeout)

            let captured: [UInt8]
            do throws(Process.Error) {
                captured = try _drainBytes(stderrRead)
            } catch {
                _abandon(child, watchdog)
                throw error
            }

            let (status, expired) = try _settle(child, watchdog)
            return Process.Output(status: status, stderr: captured, expired: expired)
        }
        internal static func _runWithBothPipes(
            _ configuration: Configuration
        ) throws(Process.Error) -> Process.Output {
            var actions = try _makeActions()
            let stdoutPipe = try _makePipe()
            let stderrPipe = try _makePipe()

            do throws(ISO.`9945`.Kernel.Process.Error) {
                try actions.add(dup2: stdoutPipe.write, to: .stdout)
                try actions.add(close: .init(stdoutPipe.read))
                try actions.add(dup2: stderrPipe.write, to: .stderr)
                try actions.add(close: .init(stderrPipe.read))
            } catch {
                throw .spawn(error)
            }

            try _addChdir(&actions, cwd: configuration.directory)

            let pid = try _spawnWithActions(configuration, actions: &actions)
            let stdoutRead = try _closeWriteEnd(stdoutPipe)
            let stderrRead = try _closeWriteEnd(stderrPipe)
            let child = Child(id: pid, configuration)
            let watchdog = try _armWatchdog(child, timeout: configuration.timeout)

            let drained: (stdout: [UInt8], stderr: [UInt8])
            do throws(Process.Error) {
                drained = try _drainConcurrently(
                    stdout: stdoutRead,
                    stderr: stderrRead
                )
            } catch {
                _abandon(child, watchdog)
                throw error
            }

            let (status, expired) = try _settle(child, watchdog)
            return Process.Output(
                status: status,
                stdout: drained.stdout,
                stderr: drained.stderr,
                expired: expired
            )
        }
    }

    extension Process.Spawn {
        internal static func _makeActions() throws(Process.Error)
            -> ISO.`9945`.Kernel.Process.Spawn.Actions
        {
            do throws(ISO.`9945`.Kernel.Process.Error) {
                return try ISO.`9945`.Kernel.Process.Spawn.Actions()
            } catch {
                throw .spawn(error)
            }
        }
        internal static func _makePipe() throws(Process.Error) -> ISO.`9945`.Kernel.Pipe.Descriptors {
            do throws(ISO.`9945`.Kernel.Pipe.Error) {
                return try Kernel.Pipe.pipe()
            } catch {
                throw .capture(error.code)
            }
        }
        internal static func _addChdir(
            _ actions: inout ISO.`9945`.Kernel.Process.Spawn.Actions,
            cwd: Path::Path?
        ) throws(Process.Error) {
            guard let cwd else { return }
            do throws(ISO.`9945`.Kernel.Process.Error) {
                try unsafe actions.add(chdir: cwd.view.pointer)
            } catch {
                throw .spawn(error)
            }
        }
        internal static func _spawnWithActions(
            _ configuration: Configuration,
            actions: inout ISO.`9945`.Kernel.Process.Spawn.Actions
        ) throws(Process.Error) -> ISO.`9945`.Kernel.Process.ID {
            let isolated: Bool
            do throws(ISO.`9945`.Kernel.Process.Error) {
                isolated = try actions.isolate()
            } catch {
                throw .spawn(error)
            }

            let vector = try _spawnVector(configuration)
            let envp = _flattenEnvironment(configuration.environment)
            do throws(Path.String.Error<ISO.`9945`.Kernel.Process.Error>) {
                return try unsafe Path.scope.array(vector, envp) {
                    (
                        vectorPtr: UnsafePointer<UnsafePointer<Path.Char>?>,
                        envpPtr: UnsafePointer<UnsafePointer<Path.Char>?>
                    ) throws(ISO.`9945`.Kernel.Process.Error) -> ISO.`9945`.Kernel.Process.ID in
                    guard let path = unsafe vectorPtr[0] else {
                        preconditionFailure("spawn vector always contains the executable path")
                    }
                    return try unsafe ISO.`9945`.Kernel.Process.Spawn.spawn(
                        path: path,
                        argv: vectorPtr + 1,
                        envp: envpPtr,
                        actions: actions,
                        isolation: isolated ? .isolated : .inherited,
                        group: configuration.group == .own ? .same : nil
                    )
                }
            } catch {
                switch error {
                case .conversion(.interiorNUL(let index)):
                    throw .invalidPath(index: _spawnVectorIndex(index))

                case .body(let posixError):
                    throw .spawn(posixError)
                }
            }
        }
        internal static func _closeErrorCode(
            _ error: ISO.`9945`.Kernel.Close.Error
        ) -> Error::Error.Code {
            switch error {
            case .handle(let e): return e.code
            case .platform(let e): return e.code
            }
        }
        internal static func _closeWriteEnd(
            _ pipe: consuming ISO.`9945`.Kernel.Pipe.Descriptors
        ) throws(Process.Error) -> ISO.`9945`.Kernel.Descriptor {
            do throws(ISO.`9945`.Kernel.Close.Error) {
                return try ISO.`9945`.Kernel.Pipe.Close.write(pipe)
            } catch {
                throw .capture(_closeErrorCode(error))
            }
        }
        internal static func _drainBytes(
            _ descriptor: consuming ISO.`9945`.Kernel.Descriptor
        ) throws(Process.Error) -> [UInt8] {
            do throws(ISO.`9945`.Kernel.IO.Read.Error) {
                return try _drain(descriptor)
            } catch {
                throw .capture(error.code)
            }
        }
        internal static func _drain(
            _ descriptor: consuming ISO.`9945`.Kernel.Descriptor
        ) throws(ISO.`9945`.Kernel.IO.Read.Error) -> [UInt8] {
            var buffer: [UInt8] = []
            var chunk = [UInt8](repeating: 0, count: 4096)
            while true {
                let n = try chunk.withUnsafeMutableBufferPointer {
                    (
                        raw: inout UnsafeMutableBufferPointer<UInt8>
                    ) throws(ISO.`9945`.Kernel.IO.Read.Error) -> Int in
                    let bytes = UnsafeMutableRawBufferPointer(raw)
                    return try unsafe Int(clamping: Kernel.IO.Read.read(descriptor, into: bytes))
                }
                if n == 0 { break }
                buffer.append(contentsOf: chunk.prefix(n))
            }
            return buffer
        }
    }

    extension Process.Spawn {
        internal static func _drainConcurrently(
            stdout stdoutDescriptor: consuming ISO.`9945`.Kernel.Descriptor,
            stderr stderrDescriptor: consuming ISO.`9945`.Kernel.Descriptor
        ) throws(Process.Error) -> (stdout: [UInt8], stderr: [UInt8]) {
            var stdoutBuffer: [UInt8] = []
            var stderrBuffer: [UInt8] = []
            var chunk = [UInt8](repeating: 0, count: 4096)

            var stdoutDone = false
            var stderrDone = false

            while !(stdoutDone && stderrDone) {
                var entries: [ISO.`9945`.Kernel.Poll.Entry] = []
                entries.reserveCapacity(2)
                entries.append(
                    ISO.`9945`.Kernel.Poll.Entry(
                        stdoutDescriptor,
                        requested: [.input]
                    )
                )
                entries.append(
                    ISO.`9945`.Kernel.Poll.Entry(
                        stderrDescriptor,
                        requested: [.input]
                    )
                )

                if stdoutDone {
                    entries[0].descriptor = -1
                }
                if stderrDone {
                    entries[1].descriptor = -1
                }

                do throws(Error::Error) {
                    _ = try Kernel.Poll.poll(&entries, timeout: -1)
                } catch {
                    throw .capture(error.code)
                }

                if !stdoutDone, !entries[0].returned.isEmpty {
                    let n: Int
                    do throws(ISO.`9945`.Kernel.IO.Read.Error) {
                        n = try chunk.withUnsafeMutableBufferPointer {
                            (
                                raw: inout UnsafeMutableBufferPointer<UInt8>
                            ) throws(ISO.`9945`.Kernel.IO.Read.Error) -> Int in
                            let bytes = UnsafeMutableRawBufferPointer(raw)
                            return try unsafe Int(
                                clamping: Kernel.IO.Read.read(
                                    stdoutDescriptor,
                                    into: bytes
                                )
                            )
                        }
                    } catch {
                        throw .capture(error.code)
                    }
                    if n == 0 {
                        stdoutDone = true
                    } else {
                        stdoutBuffer.append(contentsOf: chunk.prefix(n))
                    }
                }

                if !stderrDone, !entries[1].returned.isEmpty {
                    let n: Int
                    do throws(ISO.`9945`.Kernel.IO.Read.Error) {
                        n = try chunk.withUnsafeMutableBufferPointer {
                            (
                                raw: inout UnsafeMutableBufferPointer<UInt8>
                            ) throws(ISO.`9945`.Kernel.IO.Read.Error) -> Int in
                            let bytes = UnsafeMutableRawBufferPointer(raw)
                            return try unsafe Int(
                                clamping: Kernel.IO.Read.read(
                                    stderrDescriptor,
                                    into: bytes
                                )
                            )
                        }
                    } catch {
                        throw .capture(error.code)
                    }
                    if n == 0 {
                        stderrDone = true
                    } else {
                        stderrBuffer.append(contentsOf: chunk.prefix(n))
                    }
                }
            }

            return (stdout: stdoutBuffer, stderr: stderrBuffer)
        }
    }

    extension Process.Spawn {
        internal static func _armWatchdog(
            _ child: Child,
            timeout: Swift.Duration?
        ) throws(Process.Error) -> Watchdog {
            var watchdog = Watchdog()
            guard let timeout else { return watchdog }

            do throws(Process.Error) {
                let pipe = try _makePipe()
                let shutdown = ISO.`9945`.Kernel.Poll.Entry(pipe.read, requested: [.input])
                let limit = watchdog.limit
                do throws(ISO.`9945`.Kernel.Thread.Error) {
                    watchdog.thread = try Kernel.Thread.create {
                        _watchdogBody(shutdown: shutdown, child: child, timeout: timeout, limit: limit)
                    }
                } catch {
                    throw .capture(_threadErrorCode(error))
                }
                watchdog.shutdown = consume pipe
            } catch {
                _abandon(child, watchdog)
                throw error
            }
            return watchdog
        }
        internal static func _settle(
            _ child: Child,
            _ watchdog: consuming Watchdog
        ) throws(Process.Error) -> (status: Process.Status, expired: Swift.Bool) {
            do throws(ISO.`9945`.Kernel.Process.Error) {
                try Kernel.Process.Wait.exit(of: child.id)
            } catch {
                _ = _disarmWatchdog(watchdog)
                throw .wait(error)
            }
            let expired = _disarmWatchdog(watchdog)
            return (try child.reap(), expired)
        }
        internal static func _abandon(_ child: Child, _ watchdog: consuming Watchdog) {
            child.signal(.kill)
            do throws(Process.Error) {
                _ = try _settle(child, watchdog)
            } catch {

            }
        }
        internal static func _disarmWatchdog(_ watchdog: consuming Watchdog) -> Swift.Bool {
            let limit = watchdog.limit
            let threadOpt: ISO.`9945`.Kernel.Thread.Handle? = consume watchdog.thread
            let shutdownOpt: ISO.`9945`.Kernel.Pipe.Descriptors? = consume watchdog.shutdown

            guard let thread = consume threadOpt, let shutdown = consume shutdownOpt else {
                return false
            }

            _writeWakeByte(shutdown.write)

            do throws(ISO.`9945`.Kernel.Thread.Error) {
                try thread.join()
            } catch {

            }
            _ = consume shutdown
            return limit.expired.load(ordering: .acquiring)
        }
        internal static func _watchdogBody(
            shutdown: ISO.`9945`.Kernel.Poll.Entry,
            child: Child,
            timeout: Swift.Duration,
            limit: Watchdog.Limit
        ) {
            var entries = [shutdown]
            guard _elapsed(timeout, before: &entries) == true else { return }
            guard !_exited(child) else { return child.signal(.kill) }

            limit.expired.store(true, ordering: .releasing)
            if child.grace > .zero {
                child.signal(.terminate)
                do throws(Kernel.Process.Descriptor.Error) {
                    let exit = Kernel.Descriptor(try Kernel.Process.Descriptor.create(pid: child.id))
                    entries.append(ISO.`9945`.Kernel.Poll.Entry(exit, requested: [.input]))
                    _ = _elapsed(child.grace, before: &entries)
                    _ = consume exit
                } catch {
                    _ = _elapsed(child.grace, before: &entries)
                }
            }
            child.signal(.kill)
        }
        internal static func _exited(_ child: Child) -> Swift.Bool {
            do throws(ISO.`9945`.Kernel.Process.Error) {
                return try Kernel.Process.Wait.exit(of: child.id, options: .no.hang)
            } catch {
                return false
            }
        }
        internal static func _elapsed(
            _ duration: Swift.Duration,
            before entries: inout [ISO.`9945`.Kernel.Poll.Entry]
        ) -> Swift.Bool? {
            let end = ContinuousClock.now + duration
            while true {
                do throws(Error::Error) {
                    let remaining = _durationToPollMilliseconds(end - ContinuousClock.now)
                    guard try Kernel.Poll.poll(&entries, timeout: remaining) == .zero else { return false }
                    if ContinuousClock.now >= end { return true }
                } catch {
                    if !error.code.isInterrupted { return nil }
                }
            }
        }
        internal static func _writeWakeByte(_ descriptor: borrowing ISO.`9945`.Kernel.Descriptor) {
            let byte: [UInt8] = [0]
            byte.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
                do throws(ISO.`9945`.Kernel.IO.Write.Error) {
                    _ = try unsafe Kernel.IO.Write.write(descriptor, from: buffer)
                } catch {

                }
            }
        }
        internal static func _threadErrorCode(
            _ error: ISO.`9945`.Kernel.Thread.Error
        ) -> Error::Error.Code {
            switch error {
            case .create(let code): return code
            case .attributes(let code): return code
            case .stack(let code): return code
            case .scheduling(let code): return code
            case .join(let code): return code
            case .detach(let code): return code
            case .keyCreate(let code): return code
            case .keySet(let code): return code
            }
        }
        internal static func _durationToPollMilliseconds(_ duration: Swift.Duration) -> Int32 {
            let components = duration.components
            let attosecondsPerMs: Int64 = 1_000_000_000_000_000
            let secondsPart = components.seconds
            let attosPart = components.attoseconds

            let msFromAttos = (attosPart + attosecondsPerMs - 1) / attosecondsPerMs
            let secondsMs = secondsPart.multipliedReportingOverflow(by: 1000)
            if secondsMs.overflow { return Int32.max }
            let total = secondsMs.partialValue.addingReportingOverflow(msFromAttos)
            if total.overflow { return Int32.max }
            if total.partialValue <= 0 { return 0 }
            if total.partialValue > Int64(Int32.max) { return Int32.max }
            return Int32(total.partialValue)
        }
    }

#endif
