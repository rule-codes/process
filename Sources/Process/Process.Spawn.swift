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

            var wiring = try Wiring(configuration, collecting: false)
            var actions = try _makeActions()
            try wiring.wire(into: &actions)
            let pid = try _spawnWithActions(configuration, actions: &actions)
            wiring.release()

            let child = Child(id: pid, configuration)
            if let bytes = wiring.bytes {
                let feed = Feed(bytes, into: wiring.takeFeed())
                do throws(Process.Error) {
                    let thread = try feed.start()
                    do throws(ISO.`9945`.Kernel.Thread.Error) {
                        try thread.detach()
                    } catch {

                    }
                } catch {
                    _abandon(child, Watchdog())
                    throw error
                }
            }
            return Process.Handle(child)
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
            let job = try _makeJob(configuration)
            let result = try _spawnWithActions(configuration, actions: actions, job: job)
            return Process.Handle(processInfo: consume result, job: consume job)
        #endif
    }

    public static func run(
        _ configuration: Configuration
    ) throws(Process.Error) -> Process.Output {

        #if os(Windows)
            guard !configuration.windows.suspended else { throw .platformUnsupported }
        #endif

        if configuration.stdin == .inherit
            && configuration.stdout == .inherit
            && configuration.stderr == .inherit
            && configuration.directory == nil
            && configuration.timeout == nil
            && configuration.limit == nil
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
        #if os(Windows)
            guard configuration.stdin == .inherit, configuration.stdout == .inherit, configuration.stderr == .inherit
            else { throw .streamPolicyUnsupported }
        #endif
        if configuration.directory != nil || configuration.limit != nil {
            throw .streamPolicyUnsupported
        }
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
            #if os(Windows)
                guard _environmentNamesMatch(Substring(Swift.String(entry.name)), name) else { continue }
                return Swift.String(entry.value)
            #else
                do throws(UTF8.ValidationError) {
                    guard _environmentNamesMatch(Substring(try Swift.String(entry.name)), name) else { continue }
                    return try Swift.String(entry.value)
                } catch {
                    continue
                }
            #endif
        }
        return nil
    }
}

#if os(Windows)
    extension Process.Spawn {
        package static func environment() -> [Swift.String: Swift.String] {
            var environment: [Swift.String: Swift.String] = [:]
            guard var iterator = Kernel.Environment.entries() else { return environment }
            while let entry = iterator.next() {
                environment[Swift.String(entry.name)] = Swift.String(entry.value)
            }
            return environment
        }
    }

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
                let deadline = try Deadline(
                    timeout: timeout,
                    keepsChildren: configuration.group == .own,
                    termination: hooks.termination
                )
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
                let deadline = try Deadline(
                    timeout: timeout,
                    keepsChildren: configuration.group == .own,
                    termination: hooks.termination
                )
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
                let deadline = try Deadline(
                    timeout: timeout,
                    keepsChildren: configuration.group == .own,
                    termination: hooks.termination
                )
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
                let deadline = try Deadline(
                    timeout: timeout,
                    keepsChildren: configuration.group == .own,
                    termination: hooks.termination
                )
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

            default:
                throw .streamPolicyUnsupported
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
            var wiring = try Wiring(configuration, collecting: true)
            var actions = try _makeActions()
            try wiring.wire(into: &actions)
            try _addChdir(&actions, cwd: configuration.directory)

            let pid = try _spawnWithActions(configuration, actions: &actions)
            wiring.release()

            let child = Child(id: pid, configuration)
            var feed: Feed?
            var writer: ISO.`9945`.Kernel.Thread.Handle?
            let watchdog: Watchdog
            do throws(Process.Error) {
                if let bytes = wiring.bytes {
                    let started = Feed(bytes, into: wiring.takeFeed())
                    writer = try started.start()
                    feed = started
                }
            } catch {
                _abandon(child, Watchdog())
                throw error
            }
            do throws(Process.Error) {
                watchdog = try _armWatchdog(child, timeout: configuration.timeout, limited: configuration.limit != nil)
            } catch {
                _join(writer.take())
                throw error
            }

            let captured = wiring.stdout.isValid
            let complained = wiring.stderr.isValid
            let drained: Drained
            do throws(Process.Error) {
                drained = try _drain(&wiring, limit: configuration.limit.map { Swift.Int(clamping: $0) }, child: child, watchdog)
            } catch {
                _abandon(child, watchdog)
                _join(writer.take())
                throw error
            }

            let settled: (status: Process.Status, expired: Swift.Bool)
            do throws(Process.Error) {
                settled = try _settle(child, watchdog)
            } catch {
                _join(writer.take())
                throw error
            }
            _join(writer.take())
            if let failure = feed?.failure { throw failure }
            return Process.Output(
                status: settled.status,
                stdout: captured ? drained.stdout : nil,
                stderr: complained ? drained.stderr : nil,
                expired: settled.expired,
                overflowed: drained.overflowed
            )
        }

        private static func _join(_ thread: consuming ISO.`9945`.Kernel.Thread.Handle?) {
            do throws(ISO.`9945`.Kernel.Thread.Error) {
                try thread?.join()
            } catch {

            }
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

            let environment = _environment(configuration)
            let vector = try _spawnVector(configuration, environment: environment)
            let entries = environment.map(_flattenEnvironment)
            let strings = vector + (entries ?? [])
            if let index = strings.firstIndex(where: { $0.contains(0) }) {
                throw .invalidPath(index: _spawnVectorIndex(index))
            }

            return try unsafe _withPointers(to: vector, entries) {
                (
                    vectorPtr: UnsafePointer<UnsafePointer<Path.Char>?>,
                    envpPtr: UnsafePointer<UnsafePointer<Path.Char>?>?
                ) throws(Process.Error) -> ISO.`9945`.Kernel.Process.ID in
                guard let path = unsafe vectorPtr[0] else {
                    preconditionFailure("spawn vector always contains the executable path")
                }
                return try unsafe _spawn(
                    configuration,
                    path: path,
                    argv: vectorPtr + 1,
                    envp: envpPtr,
                    actions: actions,
                    isolation: isolated ? .isolated : .inherited
                )
            }
        }

        @unsafe
        private static func _spawn(
            _ configuration: Configuration,
            path: UnsafePointer<Path.Char>,
            argv: UnsafePointer<UnsafePointer<Path.Char>?>,
            envp: UnsafePointer<UnsafePointer<Path.Char>?>?,
            actions: borrowing ISO.`9945`.Kernel.Process.Spawn.Actions,
            isolation: ISO.`9945`.Kernel.Process.Spawn.Isolation
        ) throws(Process.Error) -> ISO.`9945`.Kernel.Process.ID {
            let group: ISO.`9945`.Kernel.Process.Group.Target? =
                switch configuration.group {
                case .inherited: nil
                case .own: configuration.session ? nil : .same
                case .id(let id): .id(id)
                }

            #if os(macOS)
                let quality = configuration.quality?.priority
            #else
                let quality: UInt32? = nil
            #endif

            if let identity = configuration.identity, identity != .init() {
                do throws(ISO.`9945`.Kernel.Process.Spawn.Failure) {
                    return try unsafe ISO.`9945`.Kernel.Process.Spawn.spawn(
                        path: path,
                        argv: argv,
                        envp: envp,
                        actions: actions,
                        isolation: isolation,
                        group: group,
                        session: configuration.session ? .new : .inherited,
                        quality: quality,
                        identity: identity
                    )
                } catch {
                    throw .launch(error)
                }
            }

            do throws(ISO.`9945`.Kernel.Process.Error) {
                return try unsafe ISO.`9945`.Kernel.Process.Spawn.spawn(
                    path: path,
                    argv: argv,
                    envp: envp,
                    actions: actions,
                    isolation: isolation,
                    group: group,
                    session: configuration.session ? .new : .inherited,
                    quality: quality
                )
            } catch {
                throw .spawn(error)
            }
        }
        internal static func _closeWriteEnd(
            _ pipe: consuming ISO.`9945`.Kernel.Pipe.Descriptors
        ) throws(Process.Error) -> ISO.`9945`.Kernel.Descriptor {
            do throws(ISO.`9945`.Kernel.Close.Error) {
                return try ISO.`9945`.Kernel.Pipe.Close.write(pipe)
            } catch {
                switch error {
                case .handle(let failure): throw .capture(failure.code)
                case .platform(let failure): throw .capture(failure.code)
                }
            }
        }
    }

    extension Process.Spawn {
        internal static func _drain(
            _ wiring: inout Wiring,
            limit: Swift.Int?,
            child: Child,
            _ watchdog: borrowing Watchdog
        ) throws(Process.Error) -> Drained {
            var drained = Drained()
            var chunk = [UInt8](repeating: 0, count: 65_536)

            var stdoutDone = !wiring.stdout.isValid
            var stderrDone = !wiring.stderr.isValid

            while !(stdoutDone && stderrDone) {
                let ended = !drained.overflowed.isEmpty && _exited(child)
                if ended {
                    if drained.overflowed.contains(.stdout) { stdoutDone = true }
                    if drained.overflowed.contains(.stderr) { stderrDone = true }
                    if stdoutDone && stderrDone { break }
                }

                var entries: [ISO.`9945`.Kernel.Poll.Entry] = []
                entries.reserveCapacity(2)
                entries.append(ISO.`9945`.Kernel.Poll.Entry(wiring.stdout, requested: [.input]))
                entries.append(ISO.`9945`.Kernel.Poll.Entry(wiring.stderr, requested: [.input]))
                if stdoutDone { entries[0].descriptor = -1 }
                if stderrDone { entries[1].descriptor = -1 }

                do throws(Error::Error) {
                    _ = try Kernel.Poll.poll(&entries, timeout: drained.overflowed.isEmpty ? -1 : 10)
                } catch {
                    if error.code.isInterrupted { continue }
                    throw .capture(error.code)
                }

                if ended {
                    if entries[0].returned.isEmpty { stdoutDone = true }
                    if entries[1].returned.isEmpty { stderrDone = true }
                }

                let before = drained.overflowed
                if !stdoutDone, !entries[0].returned.isEmpty {
                    stdoutDone = try _take(
                        wiring.stdout,
                        through: &chunk,
                        into: &drained.stdout,
                        limit: limit,
                        overflowed: &drained.overflowed,
                        as: .stdout
                    )
                }
                if !stderrDone, !entries[1].returned.isEmpty {
                    stderrDone = try _take(
                        wiring.stderr,
                        through: &chunk,
                        into: &drained.stderr,
                        limit: limit,
                        overflowed: &drained.overflowed,
                        as: .stderr
                    )
                }
                if before.isEmpty, !drained.overflowed.isEmpty { watchdog.overflow() }
            }

            wiring.stdout = .invalid
            wiring.stderr = .invalid
            return drained
        }

        private static func _take(
            _ descriptor: borrowing ISO.`9945`.Kernel.Descriptor,
            through chunk: inout [UInt8],
            into buffer: inout [UInt8],
            limit: Swift.Int?,
            overflowed: inout Process.Output.Overflow,
            as stream: Process.Output.Overflow
        ) throws(Process.Error) -> Swift.Bool {
            let count: Swift.Int
            do throws(ISO.`9945`.Kernel.IO.Read.Error) {
                count = try chunk.withUnsafeMutableBufferPointer {
                    (
                        raw: inout UnsafeMutableBufferPointer<UInt8>
                    ) throws(ISO.`9945`.Kernel.IO.Read.Error) -> Swift.Int in
                    let bytes = UnsafeMutableRawBufferPointer(raw)
                    return try unsafe Swift.Int(clamping: Kernel.IO.Read.read(descriptor, into: bytes))
                }
            } catch {
                throw .capture(error.code)
            }
            guard count > 0 else { return true }
            guard let limit else {
                buffer.append(contentsOf: chunk.prefix(count))
                return false
            }
            let room = Swift.max(limit - buffer.count, 0)
            buffer.append(contentsOf: chunk.prefix(Swift.min(count, room)))
            if count > room { overflowed.insert(stream) }
            return false
        }
    }

    extension Process.Spawn {
        internal static func _armWatchdog(
            _ child: Child,
            timeout: Swift.Duration?,
            limited: Swift.Bool = false
        ) throws(Process.Error) -> Watchdog {
            var watchdog = Watchdog()
            guard timeout != nil || limited else { return watchdog }

            do throws(Process.Error) {
                let pipe = try _makePipe()
                let overflow = try _makePipe()
                let shutdown = ISO.`9945`.Kernel.Poll.Entry(pipe.read, requested: [.input])
                let overflowed = ISO.`9945`.Kernel.Poll.Entry(overflow.read, requested: [.input])
                let limit = watchdog.limit
                do throws(ISO.`9945`.Kernel.Thread.Error) {
                    watchdog.thread = try Kernel.Thread.create {
                        _watchdogBody(
                            shutdown: shutdown,
                            overflowed: overflowed,
                            child: child,
                            timeout: timeout,
                            limit: limit
                        )
                    }
                } catch {
                    switch error {
                    case .create(let code), .attributes(let code), .stack(let code), .scheduling(let code),
                        .join(let code), .detach(let code), .keyCreate(let code), .keySet(let code):
                        throw .capture(code)
                    }
                }
                watchdog.shutdown = consume pipe
                watchdog.excess = consume overflow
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
            overflowed: ISO.`9945`.Kernel.Poll.Entry,
            child: Child,
            timeout: Swift.Duration?,
            limit: Watchdog.Limit
        ) {
            var entries = [shutdown, overflowed]
            guard let elapsed = _elapsed(timeout ?? .seconds(Swift.Int32.max), before: &entries) else { return }
            if !elapsed {
                guard entries[0].returned.isEmpty, !entries[1].returned.isEmpty else { return }
            }
            guard !_exited(child) else { return child.signal(.kill) }

            if elapsed { limit.expired.store(true, ordering: .releasing) }
            entries = [shutdown]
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
