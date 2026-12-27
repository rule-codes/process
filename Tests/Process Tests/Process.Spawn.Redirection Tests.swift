#if IO && !os(Windows)

    import ISO_9945_Kernel_Process
    import Path
    import Process
    import Testing

    extension Process.Spawn {
        @Suite
        struct Redirections {}
    }

    extension Process.Spawn.Redirections {
        typealias Outputs = Process.Spawn.Outputs

        static func shell(
            _ script: Swift.String,
            stdin: Process.Stream = .inherit,
            stdout: Process.Stream = .pipe,
            stderr: Process.Stream = .pipe,
            timeout: Swift.Duration? = nil,
            limit: Cardinal? = nil
        ) -> Process.Spawn.Configuration {
            .init(
                executable: "/bin/sh",
                arguments: ["-c", script],
                stdin: stdin,
                stdout: stdout,
                stderr: stderr,
                timeout: timeout,
                limit: limit
            )
        }

        static func text(_ bytes: [UInt8]?) -> Swift.String { Outputs.text(bytes) }

        static func file(_ directory: Swift.String, _ name: Swift.String) throws -> Path::Path {
            try Path::Path(validating: "\(directory)/\(name)")
        }

        static func contents(_ directory: Swift.String, _ name: Swift.String) throws -> Swift.String {
            text(try Process.Spawn.run(shell("cat \(directory)/\(name)")).stdout)
        }

        static func both(_ configuration: Process.Spawn.Configuration) async throws -> [Process.Output] {
            [try Process.Spawn.run(configuration), try await Process.Spawn.output(of: configuration)]
        }

        @Test(.timeLimit(.minutes(1)))
        func `the null device serves each stream`() async throws {
            for output in try await Self.both(Self.shell("cat; echo done", stdin: .null)) {
                #expect(Self.text(output.stdout) == "done\n")
            }
            for output in try await Self.both(Self.shell("echo out; echo err >&2", stdout: .null)) {
                #expect(output.stdout == nil)
                #expect(Self.text(output.stderr) == "err\n")
            }
            for output in try await Self.both(Self.shell("echo out; echo err >&2", stderr: .null)) {
                #expect(Self.text(output.stdout) == "out\n")
                #expect(output.stderr == nil)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a lent descriptor serves each stream and stays open`() async throws {
            try await Outputs.marked { try await Self.lend(in: $0) }
        }

        final class Held: Sendable {
            let descriptor: Kernel.Descriptor

            init(_ path: Path::Path, _ mode: Kernel.File.Open.Mode) throws {
                self.descriptor = try Kernel.File.Open.open(
                    path: path.view,
                    mode: mode,
                    permissions: .init(rawValue: 0o600),
                    options: mode.write ? [.create, .execClose] : [.execClose]
                )
            }

            var stream: Process.Stream { .descriptor(.init(descriptor)) }
        }

        static func lend(in directory: Swift.String) async throws {
            _ = try Process.Spawn.run(shell("echo lent > \(directory)/in"))
            let input = try Held(try file(directory, "in"), .read)
            let output = try Held(try file(directory, "out"), .write)
            let diagnostics = try Held(try file(directory, "err"), .write)
            let configuration = shell(
                "cat; echo to-error >&2",
                stdin: input.stream,
                stdout: output.stream,
                stderr: diagnostics.stream
            )
            #expect(try Process.Spawn.run(configuration).succeeded)
            #expect(try await Process.Spawn.output(of: configuration).succeeded)
            #expect(try contents(directory, "out") == "lent\n")
            #expect(try contents(directory, "err") == "to-error\nto-error\n")
            withExtendedLifetime((input, output, diagnostics)) {}
        }

        @Test(.timeLimit(.minutes(1)))
        func `a file by path serves each stream in its mode`() async throws {
            try await Outputs.marked { directory in
                _ = try Process.Spawn.run(Self.shell("echo from-file > \(directory)/in; echo old-old-old > \(directory)/out"))
                let input = Process.Stream.file(try Self.file(directory, "in"), .read)
                for output in try await Self.both(Self.shell("cat", stdin: input)) {
                    #expect(Self.text(output.stdout) == "from-file\n")
                }
                let written = Process.Stream.file(try Self.file(directory, "out"), .write)
                let appended = Process.Stream.file(try Self.file(directory, "log"), .append)
                _ = try await Self.both(Self.shell("echo new; echo note >&2", stdout: written, stderr: appended))
                #expect(try Self.contents(directory, "out") == "new\n")
                #expect(try Self.contents(directory, "log") == "note\nnote\n")

                let missing = Process.Stream.file(try Self.file(directory, "missing"), .read)
                #expect(throws: Process.Error.self) { try Process.Spawn.run(Self.shell("cat", stdin: missing)) }
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `standard error joined to standard output keeps the order of writing`() async throws {
            let script = "i=0; while [ $i -lt 200 ]; do echo o$i; echo e$i >&2; i=$((i+1)); done"
            let expected = (0..<200).map { "o\($0)\ne\($0)\n" }.joined()
            for output in try await Self.both(Self.shell(script, stderr: .stdout)) {
                #expect(Self.text(output.stdout) == expected)
                #expect(output.stderr == nil)
            }
            try await Outputs.marked { directory in
                let log = Process.Stream.file(try Self.file(directory, "log"), .write)
                _ = try Process.Spawn.run(Self.shell(script, stdout: log, stderr: .stdout))
                #expect(try Self.contents(directory, "log") == expected)
                #expect(try Process.Spawn.run(Self.shell("true", stdout: .inherit, stderr: .stdout)).succeeded)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `more bytes than a pipe holds go in while as many come out`() async throws {
            let bytes = (0..<4_000_000).map { UInt8(truncatingIfNeeded: $0) }
            for output in try await Self.both(Self.shell("tee /dev/stderr", stdin: .bytes(bytes))) {
                #expect(output.stdout == bytes)
                #expect(output.stderr == bytes)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a child that stops reading early is no failure`() async throws {
            let bytes = [UInt8](repeating: 7, count: 4_000_000)
            for output in try await Self.both(Self.shell("head -c 3", stdin: .bytes(bytes))) {
                #expect(output.succeeded)
                #expect(output.stdout == [7, 7, 7])
            }
            for output in try await Self.both(Self.shell("exit 0", stdin: .bytes(bytes))) {
                #expect(output.succeeded)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a child that writes without end meets the limit`() async throws {
            for output in try await Self.both(Self.shell("exec yes", limit: 1000)) {
                #expect(output.overflowed == .stdout)
                #expect(output.stdout?.count == 1000)
                #expect(!output.succeeded)
                #expect(!output.expired)
            }
            for output in try await Self.both(Self.shell("exec yes >&2", limit: 1000)) {
                #expect(output.overflowed == .stderr)
                #expect(output.stderr?.count == 1000)
            }
            for output in try await Self.both(Self.shell("yes; true", limit: 1000)) {
                #expect(output.overflowed == .stdout)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a child that writes on while it ends is read to its end, past the limit`() async throws {
            let script = "trap 'head -c 300000 /dev/zero; exit 3' TERM; head -c 2000 /dev/zero; while :; do sleep 0.05; done"
            for output in try await Self.both(Self.shell(script, limit: 1000)) {
                #expect(output.status == .exited(code: 3))
                #expect(output.overflowed == .stdout)
                #expect(output.stdout?.count == 1000)
            }
            for output in try await Self.both(Self.shell("exec >&2; \(script)", limit: 1000)) {
                #expect(output.status == .exited(code: 3))
                #expect(output.overflowed == .stderr)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a child that passes the limit once and then is quiet is ended`() throws {
            let started = ContinuousClock.now
            let output = try Process.Spawn.run(Self.shell("head -c 2000 /dev/zero; exec sleep 30", limit: 1000))
            #expect(output.status == .signaled(signal: 15))
            #expect(ContinuousClock.now - started < .seconds(25))
        }

        @Test(.timeLimit(.minutes(1)))
        func `a limit needs no captured stream, and one that is not met holds nothing back`() async throws {
            for output in try await Self.both(Self.shell("true", stdout: .inherit, stderr: .inherit, limit: 1)) {
                #expect(output.succeeded)
            }
            for output in try await Self.both(Self.shell("head -c 500000 /dev/zero; head -c 300000 /dev/zero >&2", limit: 1_000_000)) {
                #expect(output.succeeded)
                #expect(output.stdout?.count == 500_000)
                #expect(output.stderr?.count == 300_000)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a run past its limit does not wait for a grandchild that holds the pipes`() throws {
            let started = ContinuousClock.now
            for script in ["exec yes >&2", "exec yes", "yes >&2 & exec yes"] {
                let output = try Process.Spawn.run(Self.shell("sleep 30 & \(script)", limit: 1000))
                #expect(!output.overflowed.isEmpty)
                #expect(!output.succeeded)
            }
            #expect(ContinuousClock.now - started < .seconds(25))
        }

        @Test(.timeLimit(.minutes(1)))
        func `a stream that holds exactly the limit has not passed it`() async throws {
            for output in try await Self.both(Self.shell("head -c 1000 /dev/zero", limit: 1000)) {
                #expect(output.overflowed.isEmpty)
                #expect(output.stdout?.count == 1000)
                #expect(output.succeeded)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `spawn takes every stream that needs no reader`() async throws {
            try await Outputs.marked { directory in
                let log = Process.Stream.file(try Self.file(directory, "log"), .write)
                let handle = try Process.Spawn.spawn(
                    Self.shell("cat; echo err >&2", stdin: .bytes(Array("in\n".utf8)), stdout: log, stderr: .stdout)
                )
                #expect(try handle.wait() == .exited(code: 0))
                #expect(try Self.contents(directory, "log") == "in\nerr\n")
                let quiet = try Process.Spawn.spawn(Self.shell("cat", stdin: .null, stdout: .null, stderr: .null))
                #expect(try quiet.wait() == .exited(code: 0))
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `spawn starts the child in its directory`() throws {
            let handle = try Process.Spawn.spawn(
                .init(executable: "/bin/sh", arguments: ["-c", #"test "$(pwd)" = /usr"#], directory: try Path::Path(validating: "/usr"))
            )
            #expect(try handle.wait() == .exited(code: 0))
        }

        @Test(.timeLimit(.minutes(1)))
        func `a case a stream cannot take is refused`() {
            for configuration in [
                Self.shell("true", stdin: .stdout),
                Self.shell("true", stdout: .stdout),
                Self.shell("true", stdout: .bytes([])),
                Self.shell("true", stderr: .bytes([])),
            ] {
                #expect(throws: Process.Error.streamPolicyUnsupported) { try Process.Spawn.run(configuration) }
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `no descriptor is left open in the parent or the child`() async throws {
            try await Outputs.marked { directory in
                let log = Process.Stream.file(try Self.file(directory, "log"), .write)
                let count = "for n in 3 4 5 6 7 8 9; do (: <&$n) 2>/dev/null && echo $n; done; echo end"
                for output in try await Self.both(
                    Self.shell(count, stdin: .bytes([1]), stdout: .pipe, stderr: .stdout, timeout: .seconds(30), limit: 1000)
                ) {
                    #expect(Self.text(output.stdout) == "end\n")
                }
                let open = "if [ -d /proc/$PPID/fd ]; then ls /proc/$PPID/fd; else lsof -p $PPID; fi | wc -l"
                func held() throws -> Swift.Int {
                    Swift.Int(Self.text(try Process.Spawn.run(Self.shell(open)).stdout).split(whereSeparator: \.isWhitespace).first ?? "") ?? 0
                }
                let before = try held()
                for _ in 0..<100 {
                    _ = try await Self.both(
                        Self.shell("true", stdin: .bytes([1]), stdout: log, stderr: .pipe, timeout: .seconds(30), limit: 10)
                    )
                    _ = try await Self.both(Self.shell("true", stdin: .null, stdout: .pipe, stderr: .null))
                }
                #expect(try held() < before + 100)
            }
        }
    }

#endif
