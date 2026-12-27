#if !os(Windows)

    import ISO_9945
    import ISO_9945_C_Library
    import ISO_9945_Kernel_Process
    import Path
    import Testing

    import Process

    private enum Child {
        static func shell(_ script: Swift.String, _ rest: [[UInt8]] = []) -> Process.Spawn.Configuration {
            var configuration = Process.Spawn.Configuration(executable: "/bin/sh", stdout: .pipe)
            configuration.bytes.arguments = [Array("-c".utf8), Array(script.utf8)]
            if !rest.isEmpty { configuration.bytes.arguments += [Array("sh".utf8)] + rest }
            return configuration
        }

        static func said(_ configuration: Process.Spawn.Configuration) throws(Process.Error) -> [UInt8] {
            let output = try Process.Spawn.run(configuration)
            #expect(output.status == .exited(code: 0))
            return output.stdout ?? []
        }

        static func line(_ configuration: Process.Spawn.Configuration) throws(Process.Error) -> Swift.String {
            var bytes = try said(configuration)
            if bytes.last == UInt8(ascii: "\n") { bytes.removeLast() }
            return Swift.String(decoding: bytes, as: UTF8.self)
        }

        static let sleeper = Process.Spawn.Configuration(executable: "/bin/sleep", arguments: ["600"])

        static func end(_ handle: consuming Process.Handle) {
            _ = kill(Int32(handle.id), SIGKILL)
            do throws(Process.Error) {
                _ = try handle.wait()
            } catch {
                Issue.record("\(error)")
            }
        }
    }

    @Suite
    struct `Process.Spawn.Configuration Tests` {

        @Test
        func `what the caller has stays beside a change`() throws {
            let path = unsafe Swift.String(cString: try #require(getenv("PATH")))
            var configuration = Process.Spawn.Configuration(executable: "/usr/bin/env", stdout: .pipe)
            configuration.changes = ["PROCESS_TEST_CHANGE": Array("1".utf8)]
            let lines = try Process.Spawn.run(configuration).output.split(separator: "\n")
            #expect(lines.contains("PATH=\(path)"))
            #expect(lines.contains("PROCESS_TEST_CHANGE=1"))
        }

        @Test
        func `a program found by its name is told that name, not its path`() throws {
            let output = try Process.Spawn.run(.init(executable: "sh", arguments: ["-c", "echo $0"], stdout: .pipe))
            #expect(output.output == "sh\n")
        }

        @Test
        func `a name that the child's own PATH does not hold is not found`() {
            for environment in [["PATH": "/absent"], ["A": "b"]] {
                var configuration = Process.Spawn.Configuration(executable: "sh", environment: environment)
                configuration.lookup = .child
                #expect(throws: Process.Error.executableNotFound("sh")) { try Process.Spawn.run(configuration) }
            }
        }

        @Test
        func `a NUL is named by the argument that holds it, counted from the program`() {
            for (arguments, index) in [(["a\0", "b"], 1), (["a", "b\0"], 2)] {
                #expect(throws: Process.Error.invalidPath(index: index)) {
                    try Process.Spawn.run(.init(executable: "/bin/echo", arguments: arguments))
                }
            }
        }

        @Test
        func `an ending without grace has no step, and one with grace asks once`() {
            #expect(Process.Spawn.Ending.terminating(within: .zero).steps.isEmpty)
            #expect(Process.Spawn.Ending.terminating(within: .seconds(2)).steps == [.init(.terminate, wait: .seconds(2))])
        }

        @Test(.enabled(if: geteuid() == 0))
        func `the child is the stated user`() throws {
            var configuration = Child.shell("id -u")
            configuration.identity = .init(user: .init(_unchecked: 4242))
            #expect(try Child.line(configuration) == "4242")
        }

        @Test(.enabled(if: geteuid() == 0))
        func `the child is in the stated group`() throws {
            var configuration = Child.shell("id -g")
            configuration.identity = .init(group: .init(_unchecked: 4343))
            #expect(try Child.line(configuration) == "4343")
        }

        @Test(.enabled(if: geteuid() == 0))
        func `the child has the stated supplementary groups, set before the user is given up`() throws {
            var configuration = Child.shell("id -G")
            configuration.identity = .init(
                user: .init(_unchecked: 4242),
                group: .init(_unchecked: 4343),
                supplementary: [.init(_unchecked: 4444)]
            )
            #expect(try Child.line(configuration) == "4343 4444")
        }

        @Test(.enabled(if: geteuid() != 0))
        func `another user is refused without privilege with the step's typed error`() {
            var configuration = Child.shell("true")
            configuration.identity = .init(user: .root)
            #expect(throws: Process.Error.launch(.init(step: .user, code: .posix(EPERM)))) {
                try Process.Spawn.run(configuration)
            }
        }

        @Test(.enabled(if: geteuid() == 0))
        func `the working directory is entered as the child's user`() async {
            await #expect(processExitsWith: .success) {
                var configuration = Process.Spawn.Configuration(
                    executable: "/bin/sh",
                    arguments: ["-c", "true"],
                    stdout: .pipe,
                    directory: try Path::Path(validating: "/root")
                )
                configuration.identity = .init(user: .init(_unchecked: 4242), group: .init(_unchecked: 4343))
                do throws(Process.Error) {
                    _ = try Process.Spawn.run(configuration)
                    exit(1)
                } catch {
                    guard case .launch(let failure) = error, failure.step == .directory else { exit(2) }
                }
                exit(waitpid(-1, nil, WNOHANG) == -1 && errno == ECHILD ? 0 : 3)
            }
        }

        @Test
        func `a failed step leaves no child`() async {
            await #expect(processExitsWith: .success) {
                var configuration = Process.Spawn.Configuration(executable: "/no/such/program")
                configuration.identity = .init(user: .init(_unchecked: geteuid()))
                do throws(Process.Error) {
                    _ = try Process.Spawn.run(configuration)
                    exit(1)
                } catch {
                    guard case .launch(let failure) = error, failure.step == .execute else { exit(2) }
                }
                exit(waitpid(-1, nil, WNOHANG) == -1 && errno == ECHILD ? 0 : 3)
            }
        }

        @Test
        func `many children start at once from several threads`() async {
            await withTaskGroup(of: Swift.Bool.self) { group in
                for index in 0..<64 {
                    group.addTask {
                        var configuration = Child.shell("echo \(index)")
                        if index.isMultiple(of: 2) { configuration.identity = .init(user: .init(_unchecked: geteuid())) }
                        do throws(Process.Error) {
                            return try Child.line(configuration) == "\(index)"
                        } catch {
                            Issue.record("\(error)")
                            return false
                        }
                    }
                }
                for await succeeded in group { #expect(succeeded) }
            }
        }

        @Test
        func `arguments set as text reach the child and read back`() throws {
            var configuration = Process.Spawn.Configuration(executable: "/bin/echo", stdout: .pipe)
            configuration.arguments = ["first", "second"]
            #expect(configuration.arguments == ["first", "second"])
            #expect(try Child.line(configuration) == "first second")
        }

        @Test
        func `a stated environment reads back as text, and an inherited one as nil`() {
            let stated = Process.Spawn.Configuration(executable: "/bin/sh", environment: ["KEPT": "1"])
            #expect(stated.environment == ["KEPT": "1"])
            #expect(Process.Spawn.Configuration(executable: "/bin/sh").environment == nil)
        }

        @Test
        func `the child leads a new session`() throws {
            var configuration = Child.sleeper
            configuration.session = true
            let handle = try Process.Spawn.spawn(configuration)
            #expect(getsid(Int32(handle.id)) == Int32(handle.id))
            #expect(getpgid(Int32(handle.id)) == Int32(handle.id))
            Child.end(consume handle)
        }

        @Test
        func `the child joins the process group with the given id`() throws {
            var configuration = Child.sleeper
            configuration.group = .own
            let leader = try Process.Spawn.spawn(configuration)
            configuration.group = .id(.init(_unchecked: Int32(leader.id)))
            let member = try Process.Spawn.spawn(configuration)
            #expect(getpgid(Int32(member.id)) == Int32(leader.id))
            Child.end(consume member)
            Child.end(consume leader)
        }

        @Test
        func `the first argument is apart from the executable`() throws {
            var configuration = Child.shell("echo \"$0\"")
            configuration.name = Array("renamed".utf8)
            #expect(try Child.line(configuration) == "renamed")
        }

        @Test
        func `an argument that is not UTF-8 arrives unchanged`() throws {
            let bytes: [UInt8] = [0x61, 0xFF, 0xFE, 0x62]
            #expect(try Child.said(Child.shell("printf %s \"$1\"", [bytes])) == bytes)
        }

        @Test
        func `an environment value that is not UTF-8 arrives unchanged`() throws {
            let bytes: [UInt8] = [0xC3, 0x28]
            var configuration = Child.shell("printf %s \"$VALUE\"")
            configuration.changes = ["VALUE": bytes]
            #expect(try Child.said(configuration) == bytes)
        }

        @Test
        func `changes apply to the inherited environment`() throws {
            var configuration = Child.shell("printf '%s %s %s' \"${HOME-unset}\" \"${ADDED-unset}\" \"${PATH:+kept}\"")
            configuration.changes = ["ADDED": Array("new".utf8), "HOME": nil]
            #expect(try Child.line(configuration) == "unset new kept")
        }

        @Test
        func `changes apply to a whole environment`() throws {
            var configuration = Child.shell("printf '%s %s' \"${KEPT-unset}\" \"${DROPPED-unset}\"")
            configuration.environment = ["KEPT": "1", "DROPPED": "2"]
            configuration.changes = ["DROPPED": nil]
            #expect(try Child.line(configuration) == "1 unset")
        }

        @Test
        func `a name is looked up in the PATH of the child's environment`() throws {
            let directory = try Child.line(
                Child.shell(
                    "d=$(mktemp -d) && printf '#!/bin/sh\\necho found\\n' > \"$d/only-there\" "
                        + "&& chmod +x \"$d/only-there\" && echo \"$d\""
                )
            )
            var configuration = Process.Spawn.Configuration(executable: "only-there", stdout: .pipe)
            configuration.changes = ["PATH": Array(directory.utf8)]
            #expect(throws: Process.Error.executableNotFound("only-there")) {
                try Process.Spawn.run(configuration)
            }
            configuration.lookup = .child
            #expect(try Child.line(configuration) == "found")
            _ = try Child.said(Child.shell("rm -r \"$1\"", [Array(directory.utf8)]))
        }

        #if os(macOS)
            @Test
            func `a background child runs below the default priority`() throws {
                var configuration = Child.shell("ps -o pri= -p $$")
                let usual = try #require(Int(try Child.line(configuration).filter { !$0.isWhitespace }))
                configuration.quality = .background
                let lowered = try #require(Int(try Child.line(configuration).filter { !$0.isWhitespace }))
                #expect(lowered < usual)
            }

            @Test
            func `a quality of service cannot go with an identity`() {
                var configuration = Child.shell("true")
                configuration.quality = .utility
                configuration.identity = .init(user: .init(_unchecked: geteuid()))
                #expect(throws: Process.Error.launch(.init(step: .quality, code: .posix(ENOTSUP)))) {
                    try Process.Spawn.run(configuration)
                }
            }
        #endif
    }

#endif
