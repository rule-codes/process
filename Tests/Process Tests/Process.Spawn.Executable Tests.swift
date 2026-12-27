import Testing

@testable import Process

#if !os(Windows)
    import ISO_9945_C_Library
#endif

enum `Process.Spawn.Executable Tests` {}

extension `Process.Spawn.Executable Tests` {

    @Suite
    struct Test {

        #if os(Windows)
            static let interpreter = "cmd"
            static let interpreterPath = "C:\\Windows\\System32\\cmd.exe"
            static func exitArguments(_ code: Int) -> [Swift.String] { ["/C", "exit \(code)"] }
            static let echoArguments = ["/C", "echo hello"]
            static let separator: Character = "\\"
        #else
            static let interpreter = "sh"
            static let interpreterPath = "/bin/sh"
            static func exitArguments(_ code: Int) -> [Swift.String] { ["-c", "exit \(code)"] }
            static let echoArguments = ["-c", "echo hello"]
            static let separator: Character = "/"
        #endif

        #if !os(Windows)
            @Test
            func `a directory of the list may end with a separator, and only a file that may run is found`() {
                typealias Executable = Process.Spawn.Executable
                #expect(Executable._search("sh", in: "/absent:/bin/") == "/bin/sh")
                #expect(Executable._search("sh", in: "/bin") == "/bin/sh")
                #expect(Executable._search("bin", in: "/usr") == nil)
                #expect(Executable._search("passwd", in: "/etc") == nil)
            }

            @Test(.timeLimit(.minutes(1)))
            func `an empty entry of the list is the current directory, and no list finds nothing`() async {
                await #expect(processExitsWith: .success) {
                    try #require(unsafe chdir("/bin") == 0 && setenv("PATH", "", 1) == 0)
                    #expect(try Process.Spawn.Executable.resolve("sh") == "sh")
                    try #require(unsafe unsetenv("PATH") == 0)
                    #expect(throws: Process.Error.executableNotFound("sh")) { try Process.Spawn.Executable.resolve("sh") }
                }
            }
        #endif

        @Test(.timeLimit(.minutes(1)))
        func `Bare interpreter name resolves to a path containing a separator`() throws {
            let resolved = try Process.Spawn.Executable.resolve(Self.interpreter)
            #expect(resolved.contains(Self.separator))
            #expect(resolved.lowercased().contains(Self.interpreter))
        }

        @Test(.timeLimit(.minutes(1)))
        func `Value containing a separator is returned as-is`() throws {
            let resolved = try Process.Spawn.Executable.resolve(Self.interpreterPath)
            #expect(resolved == Self.interpreterPath)
        }

        @Test(.timeLimit(.minutes(1)))
        func `Bare name spawns through the fast path and reports the child's exit code`() throws {
            let output = try Process.Spawn.run(
                Process.Spawn.Configuration(
                    executable: Self.interpreter,
                    arguments: Self.exitArguments(3)
                )
            )
            #expect(output.status == .exited(code: 3))
        }

        @Test(.timeLimit(.minutes(1)))
        func `Bare name spawns through the capture path and stdout is drained`() throws {
            let output = try Process.Spawn.run(
                Process.Spawn.Configuration(
                    executable: Self.interpreter,
                    arguments: Self.echoArguments,
                    stdout: .pipe
                )
            )
            #expect(output.status == .exited(code: 0))
            let stdout = try #require(output.stdout)
            #expect(stdout.starts(with: Array("hello".utf8)))
        }

        @Test(.timeLimit(.minutes(1)))
        func `Unresolvable bare name throws executableNotFound naming the program`() throws {
            let name = "swift-process-no-such-program-4f9c1e"
            do throws(Process.Error) {
                _ = try Process.Spawn.Executable.resolve(name)
                Issue.record("expected throw, got success")
            } catch {
                #expect(error == .executableNotFound(name))
            }
            do throws(Process.Error) {
                _ = try Process.Spawn.run(Process.Spawn.Configuration(executable: name))
                Issue.record("expected throw, got success")
            } catch {
                #expect(error == .executableNotFound(name))
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `directories(in:) splits on the platform separator and preserves empty entries`() {
            #if os(Windows)
                let list = "C:\\one;C:\\two;;C:\\three"
                let expected: [Swift.Substring] = ["C:\\one", "C:\\two", "", "C:\\three"]
            #else
                let list = "/one:/two::/three"
                let expected: [Swift.Substring] = ["/one", "/two", "", "/three"]
            #endif
            #expect(Process.Spawn.Executable.directories(in: list) == expected)
        }

        @Test(.timeLimit(.minutes(1)))
        func `directories(in:) does not split on the other platform's separator`() {
            #if os(Windows)
                let foreign = "/one:/two"
            #else
                let foreign = "one;two"
            #endif
            #expect(Process.Spawn.Executable.directories(in: foreign).count == 1)
        }

        #if os(Windows)
            @Test(.timeLimit(.minutes(1)))
            func `PATHEXT supplies the .exe suffix for a bare Windows name`() throws {
                let resolved = try Process.Spawn.Executable.resolve("cmd")
                #expect(resolved.lowercased().hasSuffix("\\cmd.exe"))
            }

            @Test(.timeLimit(.minutes(1)))
            func `A bare Windows name that already carries .exe resolves too`() throws {
                let resolved = try Process.Spawn.Executable.resolve("cmd.exe")
                #expect(resolved.lowercased().hasSuffix("\\cmd.exe"))
            }
        #endif
    }
}
