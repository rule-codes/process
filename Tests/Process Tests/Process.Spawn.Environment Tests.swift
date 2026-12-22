#if !os(Windows)

    import Testing
    @testable import Process

    @Suite(.timeLimit(.minutes(1)))
    struct `Process.Spawn.Environment Tests` {
        @Test
        func `is written as name=value entries in name order`() {
            #expect(Process.Spawn._flattenEnvironment(["B": "2", "A": "1"]) == ["A=1", "B=2"])
        }

        @Test
        func `is the caller's own when none is given`() throws {
            let path = try #require(Process.Spawn.Executable._environmentValue("PATH"))
            let output = try Process.Spawn.run(.init(executable: "/usr/bin/env", stdout: .pipe))
            let lines = Swift.String(decoding: output.stdout ?? [], as: UTF8.self).split(separator: "\n")
            #expect(lines.contains("PATH=\(path)"))
        }
    }

#endif
