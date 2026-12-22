#if Interface && !os(Windows)

    import Path
    import Process
    import Process_Interface
    import Testing

    @Suite
    struct `Process.Program Tests` {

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
