#if !os(Windows)

    import Standard_Library_Extensions_Test_Support
    import Testing
    @testable import Process

    extension Process.Spawn.Test {
        @Suite
        struct V3 {

            @Test(.hang)
            func `256 KiB stderr does not deadlock (v2 would hang)`() throws {

                let output = try Process.Spawn.run(
                    Process.Spawn.Configuration(
                        executable: "/bin/sh",
                        arguments: [
                            "-c",
                            "dd if=/dev/zero bs=1024 count=256 1>&2 2>/dev/null; echo done",
                        ],
                        stdout: .pipe,
                        stderr: .pipe
                    )
                )
                #expect(output.status == .exited(code: 0))
                let stdoutBytes = try #require(output.stdout)
                let stderrBytes = try #require(output.stderr)

                let stdoutText = Swift.String(decoding: stdoutBytes, as: UTF8.self)
                #expect(stdoutText.contains("done"))

                #expect(
                    stderrBytes.count == 256 * 1024,
                    "expected exactly 256 KiB on stderr, got \(stderrBytes.count)"
                )
            }

            @Test(.hang)
            func `256 KiB stdout does not deadlock`() throws {
                let output = try Process.Spawn.run(
                    Process.Spawn.Configuration(
                        executable: "/bin/sh",
                        arguments: [
                            "-c",
                            "dd if=/dev/zero bs=1024 count=256 2>/dev/null; echo err 1>&2",
                        ],
                        stdout: .pipe,
                        stderr: .pipe
                    )
                )
                #expect(output.status == .exited(code: 0))
                let stdoutBytes = try #require(output.stdout)
                let stderrBytes = try #require(output.stderr)
                #expect(
                    stdoutBytes.count >= 256 * 1024,
                    "expected ≥ 256 KiB on stdout, got \(stdoutBytes.count)"
                )
                #expect(Swift.String(decoding: stderrBytes, as: UTF8.self) == "err\n")
            }

            @Test(.hang)
            func `128 KiB on both pipes does not deadlock`() throws {
                let output = try Process.Spawn.run(
                    Process.Spawn.Configuration(
                        executable: "/bin/sh",
                        arguments: [
                            "-c",
                            """
                            dd if=/dev/zero bs=1024 count=128 2>/dev/null; \
                            dd if=/dev/zero bs=1024 count=128 1>&2 2>/dev/null
                            """,
                        ],
                        stdout: .pipe,
                        stderr: .pipe
                    )
                )
                #expect(output.status == .exited(code: 0))
                let stdoutBytes = try #require(output.stdout)
                let stderrBytes = try #require(output.stderr)
                #expect(
                    stdoutBytes.count == 128 * 1024,
                    "expected exactly 128 KiB on stdout, got \(stdoutBytes.count)"
                )
                #expect(
                    stderrBytes.count == 128 * 1024,
                    "expected exactly 128 KiB on stderr, got \(stderrBytes.count)"
                )
            }

            @Test(
                .hang
            )
            func `timeout fires: sleep 30 with 1s timeout → .signaled(SIGTERM)`() throws {
                let output = try Process.Spawn.run(
                    Process.Spawn.Configuration(
                        executable: "/bin/sleep",
                        arguments: ["30"],
                        timeout: .seconds(1)
                    )
                )

                guard case .signaled(let signal) = output.status else {
                    Issue.record("expected .signaled, got \(output.status)")
                    return
                }
                #expect(signal == 15, "expected SIGTERM (15), got \(signal)")
                #expect(output.expired)
            }

            @Test(
                .hang
            )
            func `timeout does not fire when child is fast`() throws {
                let output = try Process.Spawn.run(
                    Process.Spawn.Configuration(
                        executable: "/bin/echo",
                        arguments: ["hello"],
                        timeout: .seconds(10)
                    )
                )
                #expect(output.status == .exited(code: 0))
                #expect(!output.expired)
            }

            @Test(
                .hang
            )
            func `timeout fires while pipes are armed`() throws {
                let output = try Process.Spawn.run(
                    Process.Spawn.Configuration(
                        executable: "/bin/sleep",
                        arguments: ["30"],
                        stdout: .pipe,
                        stderr: .pipe,
                        timeout: .seconds(1)
                    )
                )

                guard case .signaled(let signal) = output.status else {
                    Issue.record("expected .signaled, got \(output.status)")
                    return
                }
                #expect(signal == 15)
                #expect(output.expired)

                #expect(output.stdout != nil)
                #expect(output.stderr != nil)
            }

            @Test(
                .hang
            )
            func `partial capture survives the timeout kill`() throws {
                let output = try Process.Spawn.run(
                    Process.Spawn.Configuration(
                        executable: "/usr/bin/yes",
                        arguments: ["HELLO_BEFORE_KILL"],
                        stdout: .pipe,
                        stderr: .pipe,
                        timeout: .seconds(1)
                    )
                )

                guard case .signaled(let signal) = output.status else {
                    Issue.record("expected .signaled, got \(output.status)")
                    return
                }
                #expect(signal == 15)
                #expect(output.expired)

                let bytes = try #require(output.stdout)
                let text = Swift.String(decoding: bytes, as: UTF8.self)
                #expect(
                    text.contains("HELLO_BEFORE_KILL"),
                    "captured stdout (first 200 chars): \(text.prefix(200))"
                )
                #expect(bytes.count > 0, "expected non-empty capture")
            }

            @Test(
                .hang
            )
            func `timeout kills only the direct child, so a grandchild holding the pipe delays the return`()
                throws
            {
                let output = try Process.Spawn.run(
                    Process.Spawn.Configuration(
                        executable: "/bin/sh",
                        arguments: ["-c", "(sleep 2; echo late) & exec sleep 30"],
                        stdout: .pipe,
                        timeout: .milliseconds(200)
                    )
                )

                guard case .signaled(let signal) = output.status else {
                    Issue.record("expected .signaled, got \(output.status)")
                    return
                }
                #expect(signal == 15)
                #expect(output.expired)
                #expect(Swift.String(decoding: output.stdout ?? [], as: UTF8.self) == "late\n")
            }

            @Test(.hang)
            func `nil timeout preserves indefinite-wait behavior`() throws {
                let configuration = Process.Spawn.Configuration(
                    executable: "/usr/bin/true"
                )
                #expect(configuration.timeout == nil)
                let output = try Process.Spawn.run(configuration)
                #expect(output.status == .exited(code: 0))
            }
        }
    }

#endif
