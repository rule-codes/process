#if Interface

    import Path
    import Process
    import Process_Interface
    import Testing

    @Suite
    struct `Process.Program Tests` {

        #if os(Windows)
            @Test
            func `leading assignments and the path become the environment of the program found on it`() {
                let running = Process.Running { input throws(Process.Error) in
                    let configuration = input.configuration
                    let said = [configuration.environment?["A"] ?? "", configuration.environment?["PATH"] ?? ""]
                    return Process.Output(
                        status: .exited(code: 0),
                        stdout: Array(said.joined(separator: " ").utf8),
                        stderr: Array(configuration.arguments.joined(separator: " ").utf8)
                    )
                }
                let program = Process.Program(running: running, path: ["C:\\Windows\\System32"])
                let output = program.run(["A=1", "cmd", "/c", "exit"])
                #expect(output.output == "1 C:\\Windows\\System32")
                #expect(output.error == "/c exit")
            }
        #else
            @Test
            func `a program is found on the path and its output is read as text`() {
                let program = Process.Program(running: .spawn, path: ["/usr/bin", "/bin"])
                let output = program.run(["sh", "-c", "echo ' out '; echo err >&2; exit 3"])
                #expect(output.output == " out \n")
                #expect(output.error == "err\n")
                #expect(output.said == "err\nout")
                #expect(output.exit == "exit status 3")
                #expect(!output.succeeded)
                #expect(!output.signaled)
            }
        #endif

        @Test
        func `no words at all are answered too`() {
            let running = Process.Running { _ throws(Process.Error) in throw .executableNotFound("") }
            #expect(Process.Program(running: running, path: []).run([]).error.hasPrefix(": "))
        }

        @Test
        func `a program that cannot be started ends with 127 and says why`() {
            let running = Process.Running { input throws(Process.Error) in
                throw .executableNotFound(input.configuration.executable)
            }
            let output = Process.Program(running: running, path: []).run(["absent"])
            #expect(output.status == .exited(code: 127))
            #expect(output.error.hasPrefix("absent: "))
            #expect(output.tail == output.error)
        }
    }

#endif
