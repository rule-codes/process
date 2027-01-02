#if Interface && !os(Windows)

    import Process
    import Process_Interface
    import Standard_Library_Extensions_Test_Support
    import Testing

    extension Process.Running {
        @Suite
        struct Test {
            @Test(.hang)
            func `Running answered by a spawn gives what Process.Spawn.run gives`() throws {
                let configuration = Process.Spawn.Configuration(
                    executable: "/bin/echo",
                    arguments: ["hello"],
                    stdout: .pipe
                )
                let running = Process.Running.spawn
                #expect(try running(configuration) == Process.Spawn.run(configuration))
            }

            @Test
            func `Running answered by a value starts no program and is handed the configuration`() throws {
                let running = Process.Running { input throws(Process.Error) in
                    guard input.configuration.executable == "known" else {
                        throw .executableNotFound(input.configuration.executable)
                    }
                    return Process.Output(status: .exited(code: 7), stdout: Array("made".utf8))
                }
                let output = try running(Process.Spawn.Configuration(executable: "known", stdout: .pipe))
                #expect(output == Process.Output(status: .exited(code: 7), stdout: Array("made".utf8)))
                #expect(throws: Process.Error.executableNotFound("absent")) {
                    try running(Process.Spawn.Configuration(executable: "absent"))
                }
            }
        }
    }
#endif
