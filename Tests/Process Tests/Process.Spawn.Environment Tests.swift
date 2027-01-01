#if !os(Windows)

    import Standard_Library_Extensions_Test_Support
    import Testing
    @testable import Process

    @Suite(.hang)
    struct `Process.Spawn.Environment Tests` {
        @Test
        func `is written as name=value entries in name order`() {
            let entries = Process.Spawn._flattenEnvironment([Array("B".utf8): Array("2".utf8), Array("A".utf8): Array("1".utf8)])
            #expect(entries == [Array("A=1".utf8), Array("B=2".utf8)])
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
