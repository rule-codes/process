#if IO && !os(Windows)

    import ISO_9945_Kernel_Process
    import Testing
    import Process

    extension Process.Spawn {
        @Suite
        struct Outputs {}
    }

    extension Process.Spawn.Outputs {
        static let deaf = "trap '' TERM; echo ready; while :; do sleep 0.1; done"

        static func configuration(
            _ script: Swift.String,
            timeout: Swift.Duration? = nil,
            grace: Swift.Duration = .seconds(20),
            group: Process.Spawn.Group = .inherited
        ) -> Process.Spawn.Configuration {
            .init(
                executable: "/bin/sh",
                arguments: ["-c", script],
                stdout: .pipe,
                stderr: .pipe,
                timeout: timeout,
                grace: grace,
                group: group
            )
        }

        static func text(_ bytes: [UInt8]?) -> Swift.String {
            Swift.String(decoding: bytes ?? [], as: UTF8.self)
        }

        static func cancelled(
            _ configuration: Process.Spawn.Configuration,
            after delay: Swift.Duration = .milliseconds(700)
        ) async throws -> Swift.Duration {
            let task = Task { () async throws in try await Process.Spawn.output(of: configuration) }
            try await Task.sleep(for: delay)
            let started = ContinuousClock.now
            task.cancel()
            await #expect(throws: Process.Error.cancelled) { try await task.value }
            return ContinuousClock.now - started
        }

        static func marked(_ body: (Swift.String) async throws -> Void) async throws {
            let output = try await Process.Spawn.output(of: configuration("mktemp -d /tmp/process-output-XXXXXX"))
            let directory = text(output.stdout).split(separator: "\n").joined()
            try #require(directory.hasPrefix("/tmp/process-output-"))
            let result: Result<Void, any Swift.Error>
            do throws(any Swift.Error) {
                try await body(directory)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            _ = try await Process.Spawn.output(of: .init(executable: "/bin/rm", arguments: ["-r", directory]))
            try result.get()
        }

        @Test(.timeLimit(.minutes(1)))
        func `both streams and the exit code arrive`() async throws {
            let output = try await Process.Spawn.output(of: Self.configuration("echo out; echo err >&2; exit 6"))
            #expect(output.status == .exited(code: 6))
            #expect(Self.text(output.stdout) == "out\n")
            #expect(Self.text(output.stderr) == "err\n")
            #expect(!output.expired)
        }

        @Test(.timeLimit(.minutes(1)))
        func `more than a pipe holds arrives on both streams`() async throws {
            let output = try await Process.Spawn.output(
                of: Self.configuration("head -c 500000 /dev/zero; head -c 400000 /dev/zero >&2")
            )
            #expect(output.stdout?.count == 500_000)
            #expect(output.stderr?.count == 400_000)
        }

        @Test(.timeLimit(.minutes(1)))
        func `inherited streams are not captured`() async throws {
            let output = try await Process.Spawn.output(of: .init(executable: "/usr/bin/true"))
            #expect(output == Process.Output(status: .exited(code: 0)))
        }

        @Test(.timeLimit(.minutes(1)))
        func `many run at once`() async throws {
            try await withThrowingTaskGroup(of: Swift.String.self) { group in
                for index in 0..<24 {
                    group.addTask {
                        Self.text(try await Process.Spawn.output(of: Self.configuration("sleep 0.2; echo \(index)")).stdout)
                    }
                }
                var seen: Set<Swift.String> = []
                for try await text in group { seen.insert(text) }
                #expect(seen.count == 24)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `cancellation gives the child its grace period and waits for it`() async throws {
            try await Self.marked { directory in
                let elapsed = try await Self.cancelled(
                    Self.configuration(
                        "echo $$ > \(directory)/id; trap 'sleep 0.5; echo cleaned > \(directory)/end; exit 0' TERM; while :; do sleep 0.1; done"
                    )
                )
                #expect(elapsed >= .milliseconds(400))
                #expect(elapsed < .seconds(15))
                let output = try await Process.Spawn.output(
                    of: Self.configuration("cat \(directory)/end; kill -0 $(cat \(directory)/id) 2>/dev/null || echo gone")
                )
                #expect(Self.text(output.stdout) == "cleaned\ngone\n")
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `cancellation kills a child that ignores the terminate signal after the grace period`() async throws {
            let elapsed = try await Self.cancelled(Self.configuration(Self.deaf, grace: .seconds(1)))
            #expect(elapsed >= .milliseconds(900))
            #expect(elapsed < .seconds(15))
        }

        @Test(.timeLimit(.minutes(1)))
        func `cancellation returns though a grandchild outside the group holds the pipe`() async throws {
            let elapsed = try await Self.cancelled(Self.configuration("sleep 30 & exec sleep 40"))
            #expect(elapsed < .seconds(15))
        }

        @Test(.timeLimit(.minutes(1)))
        func `cancellation ends the whole group`() async throws {
            try await Self.marked { directory in
                _ = try await Self.cancelled(
                    Self.configuration(
                        "sh -c 'trap : TERM; while :; do echo beat >> \(directory)/beats; sleep 0.1; done' & exec sleep 40",
                        group: .own
                    )
                )
                let output = try await Process.Spawn.output(
                    of: Self.configuration(
                        "cd \(directory); test -s beats && cp beats before && sleep 1 && cmp beats before && echo gone"
                    )
                )
                #expect(Self.text(output.stdout) == "gone\n")
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a task that is already cancelled starts nothing`() async throws {
            try await Self.marked { directory in
                let task = Task { () async throws in
                    unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
                    return try await Process.Spawn.output(of: Self.configuration("touch \(directory)/ran"))
                }
                await #expect(throws: Process.Error.cancelled) { try await task.value }
                let output = try await Process.Spawn.output(of: Self.configuration("sleep 0.3; ls \(directory)"))
                #expect(output.stdout == [])
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a timeout returns what was captured and does not throw`() async throws {
            let output = try await Process.Spawn.output(
                of: Self.configuration("echo before; exec sleep 30", timeout: .milliseconds(700))
            )
            #expect(output.status == .signaled(signal: 15))
            #expect(output.expired)
            #expect(Self.text(output.stdout) == "before\n")
        }

        @Test(.timeLimit(.minutes(1)))
        func `a timeout kills a child that ignores the terminate signal`() async throws {
            let output = try await Process.Spawn.output(
                of: Self.configuration(Self.deaf, timeout: .milliseconds(500), grace: .milliseconds(500))
            )
            #expect(output.status == .signaled(signal: 9))
            #expect(output.expired)
        }

        @Test(.timeLimit(.minutes(1)))
        func `cancelling the async wait of a handle stops and reaps the child`() async throws {
            let (ids, started) = AsyncStream.makeStream(of: ISO.`9945`.Kernel.Process.ID.self)
            let task = Task { () async throws -> Process.Status in
                let handle = try Process.Spawn.spawn(.init(executable: "/bin/sleep", arguments: ["30"]))
                started.yield(handle.id)
                return try await handle.wait()
            }
            var iterator = ids.makeAsyncIterator()
            let id = try #require(await iterator.next())
            try await Task.sleep(for: .milliseconds(300))
            task.cancel()
            await #expect(throws: Process.Error.cancelled) { try await task.value }
            #expect(!ISO.`9945`.Kernel.Process.Kill.exists(id))
        }
    }

#endif
