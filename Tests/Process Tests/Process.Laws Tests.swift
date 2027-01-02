#if Interface
    import Process
    import Process_Interface
    import Process_Interface_Test_Support
    import Standard_Library_Extensions_Test_Support
    import Testing

    @Suite(.hang)
    struct `Process.Laws Tests` {}

    extension `Process.Laws Tests` {

        private static func answering(_ output: Process.Output) -> Process.Running {
            Process.Running { _ throws(Process.Error) in output }
        }

        private static func asking(
            stdout: Process.Stream = .pipe,
            stderr: Process.Stream = .pipe,
            timeout: Duration? = nil,
            limit: Cardinal? = nil
        ) -> Process.Spawn.Configuration {
            Process.Spawn.Configuration(
                executable: "asked",
                stdout: stdout,
                stderr: stderr,
                timeout: timeout,
                limit: limit
            )
        }

        @Test
        func `a value a test made keeps every law`() throws {
            let running = Self.answering(Process.Output(status: .exited(code: 1), stdout: [1, 2], stderr: [3]))
            #expect(try Process.Laws.captures(running, onlyWhatIsAskedBy: Self.asking()))
            #expect(try Process.Laws.captures(running, onlyWhatIsAskedBy: Self.asking(limit: 2)))
            #expect(try Process.Laws.ends(running, asAskedBy: Self.asking()))
        }

        @Test
        func `bytes of a stream that is not piped break captures`() throws {
            let out = Self.answering(Process.Output(status: .exited(code: 0), stdout: [1]))
            let err = Self.answering(Process.Output(status: .exited(code: 0), stderr: [1]))
            #expect(try !Process.Laws.captures(out, onlyWhatIsAskedBy: Self.asking(stdout: .inherit)))
            #expect(try !Process.Laws.captures(err, onlyWhatIsAskedBy: Self.asking(stderr: .stdout)))
        }

        @Test
        func `more bytes than the limit break captures`() throws {
            let running = Self.answering(Process.Output(status: .exited(code: 0), stdout: [1, 2, 3]))
            #expect(try !Process.Laws.captures(running, onlyWhatIsAskedBy: Self.asking(limit: 2)))
        }

        @Test
        func `an overflow without a limit, below it or without bytes breaks captures`() throws {
            var full = Process.Output(status: .signaled(signal: 9), stdout: [1])
            full.overflowed = .stdout
            #expect(try Process.Laws.captures(Self.answering(full), onlyWhatIsAskedBy: Self.asking(limit: 1)))
            #expect(try !Process.Laws.captures(Self.answering(full), onlyWhatIsAskedBy: Self.asking()))
            #expect(try !Process.Laws.captures(Self.answering(full), onlyWhatIsAskedBy: Self.asking(limit: 2)))
            full.overflowed = .stderr
            #expect(try !Process.Laws.captures(Self.answering(full), onlyWhatIsAskedBy: Self.asking(limit: 1)))
        }

        @Test
        func `a program that is only stopped breaks ends`() throws {
            let running = Self.answering(Process.Output(status: .stopped(signal: 19)))
            #expect(try !Process.Laws.ends(running, asAskedBy: Self.asking()))
        }

        @Test
        func `an expired program that had no timeout breaks ends`() throws {
            var output = Process.Output(status: .signaled(signal: 9))
            output.expired = true
            #expect(try Process.Laws.ends(Self.answering(output), asAskedBy: Self.asking(timeout: .seconds(1))))
            #expect(try !Process.Laws.ends(Self.answering(output), asAskedBy: Self.asking()))
        }

        #if !os(Windows)
            private static func shell(
                _ script: String,
                stdout: Process.Stream,
                stderr: Process.Stream,
                timeout: Duration? = nil,
                limit: Cardinal? = nil
            ) -> Process.Spawn.Configuration {
                Process.Spawn.Configuration(
                    executable: "/bin/sh",
                    arguments: ["-c", script],
                    stdout: stdout,
                    stderr: stderr,
                    timeout: timeout,
                    limit: limit
                )
            }

            @Test(arguments: [
                shell("echo out; echo err >&2", stdout: .pipe, stderr: .pipe),
                shell("echo out; echo err >&2", stdout: .pipe, stderr: .null),
                shell("echo out; echo err >&2", stdout: .null, stderr: .pipe),
                shell("echo out; echo err >&2", stdout: .pipe, stderr: .stdout),
                shell("echo out; echo err >&2; exit 3", stdout: .null, stderr: .null),
                shell("echo out", stdout: .pipe, stderr: .null, limit: 4),
                shell("echo out; exec sleep 1000", stdout: .pipe, stderr: .null, limit: 2),
                shell("kill -9 $$", stdout: .null, stderr: .null),
                shell("exec sleep 1000", stdout: .pipe, stderr: .null, timeout: .zero),
            ])
            func `a spawn keeps every law`(_ configuration: Process.Spawn.Configuration) throws {
                #expect(try Process.Laws.captures(Process.Running.spawn, onlyWhatIsAskedBy: configuration))
                #expect(try Process.Laws.ends(Process.Running.spawn, asAskedBy: configuration))
            }
        #endif
    }
#endif
