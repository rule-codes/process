#if os(Windows)
    import Standard_Library_Extensions_Test_Support
    import Testing
    import Windows_Kernel_Process
    import WinSDK
    import Process

    @Suite
    struct `Process.Spawn.Windows Tests` {

        private static let powershell = #"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"#

        private static let report = #"""
            $type = Add-Type -PassThru -Namespace Probe -Name Console -MemberDefinition @'
            [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
            public struct Startup {
                public int cb; public System.IntPtr reserved, desktop, title;
                public int x, y, width, height, columns, rows, fill, flags; public short show, reserved2;
                public System.IntPtr reservedBytes, input, output, error;
            }
            [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern void GetStartupInfoW(out Startup startup);
            [DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] list, uint count);
            '@
            $startup = New-Object Probe.Console+Startup
            [Probe.Console]::GetStartupInfoW([ref]$startup)
            $count = [Probe.Console]::GetConsoleProcessList((New-Object uint32[] 64), 64)
            $title = [Runtime.InteropServices.Marshal]::PtrToStringUni($startup.title)
            [Console]::Out.WriteLine("count=$count;show=$($startup.show);title=$title;")
            """#

        private static func probe(
            _ options: Microsoft.Windows32.Kernel.Process.Spawn.Options
        ) throws(Process.Error) -> Swift.String {
            var configuration = Process.Spawn.Configuration(
                executable: powershell,
                arguments: ["-NoProfile", "-NonInteractive", "-Command", report],
                stdout: .pipe,
                stderr: .pipe
            )
            configuration.windows = options
            let output = try Process.Spawn.run(configuration)
            return Swift.String(decoding: (output.stdout ?? []) + (output.stderr ?? []), as: UTF8.self)
        }

        private static func waiter(
            group: Process.Spawn.Group = .inherited
        ) -> Process.Spawn.Configuration {
            .init(executable: #"C:\Windows\System32\waitfor.exe"#, arguments: ["/t", "60", "ProcessSpawnWindows\(UInt32.random(in: .min ... .max))"], group: group)
        }

        @Test
        func `an inherited console is shared with the parent`() throws {
            var list: [DWORD] = Array(repeating: 0, count: 64)
            let parent = unsafe GetConsoleProcessList(&list, 64)
            let answer = try Self.probe(.init())
            #expect(answer.contains("count=0;") == (parent == 0))
        }

        @Test(
            .hang,
            arguments: [
                Microsoft.Windows32.Kernel.Process.Spawn.Console.new, .windowless,
            ]
        )
        func `a console of its own holds only the child`(
            _ console: Microsoft.Windows32.Kernel.Process.Spawn.Console
        ) throws {
            #expect(try Self.probe(.init(console: console)).contains("count=1;"))
        }

        @Test(arguments: [
            (Microsoft.Windows32.Kernel.Process.Spawn.Console.detached, Int32(1)),
            (.windowless, Int32(0)),
        ])
        func `a detached child has no console`(
            _ console: Microsoft.Windows32.Kernel.Process.Spawn.Console,
            _ code: Int32
        ) throws {
            var configuration = Process.Spawn.Configuration(
                executable: #"C:\Windows\System32\cmd.exe"#,
                arguments: ["/D", "/C", "echo x>CONOUT$"]
            )
            configuration.windows.console = console
            let status = try Process.Spawn.run(configuration).status
            #expect(status == .exited(code: code), "\(status)")
        }

        @Test
        func `the child is told how its window shows and what it is called`() throws {
            let answer = try Self.probe(.init(window: .init(show: .hidden, title: "a probe")))
            #expect(answer.contains("show=0;title=a probe;"))
        }

        @Test
        func `a child in its own group ends on a console interrupt`() throws {
            let handle = try Process.Spawn.spawn(Self.waiter(group: .own))
            #expect(try !handle.exited(within: .seconds(1)))
            try handle.signal(.interrupt)
            #expect(try handle.exited(within: .seconds(10)))
        }

        @Test
        func `a wrong password is the typed error and stays unprinted`() {
            var configuration = Self.waiter()
            configuration.windows.credentials = .init(user: "no-such-user", password: .init("s3cret-word"))
            #expect(!"\(configuration)".contains("s3cret-word"))
            do throws(Process.Error) {
                _ = try Process.Spawn.spawn(configuration)
                Issue.record("expected the logon to fail")
            } catch {
                #expect(error == .spawn(.create(.win32(UInt32(ERROR_LOGON_FAILURE)))))
                #expect(!"\(error)".contains("s3cret-word"))
            }
        }

        @Test
        func `a suspended child does nothing until it is resumed`() throws {
            var configuration = Process.Spawn.Configuration(
                executable: #"C:\Windows\System32\cmd.exe"#,
                arguments: ["/D", "/C", "exit 5"]
            )
            configuration.windows.suspended = true
            let handle = try Process.Spawn.spawn(configuration)
            #expect(try !handle.exited(within: .seconds(1)))
            try handle.resume()
            #expect(try handle.wait() == .exited(code: 5))
        }

        @Test
        func `the exit code a child is ended with arrives`() throws {
            let handle = try Process.Spawn.spawn(Self.waiter())
            try handle.terminate(code: 42)
            #expect(try handle.wait() == .exited(code: 42))
        }

        @Test
        func `an ending closes with a kill when a step goes unheeded`() throws {
            let handle = try Process.Spawn.spawn(Self.waiter())
            let ending = Process.Spawn.Ending([.init(.close, wait: .milliseconds(100))])
            #expect(try handle.end(ending, code: 7) == .exited(code: 7))
        }

        @Test
        func `a grandchild ends with the job of its group`() throws {
            let script = """
                (Start-Process ping -ArgumentList '-n','60','127.0.0.1' -WindowStyle Hidden -PassThru).Id
                """
            let output = try Process.Spawn.run(
                .init(
                    executable: Self.powershell,
                    arguments: ["-NoProfile", "-NonInteractive", "-Command", script],
                    stdout: .pipe,
                    group: .own
                )
            )
            let text = Swift.String(decoding: output.stdout ?? [], as: UTF8.self)
            let id = try #require(DWORD(text.filter(\.isNumber)))
            if let grandchild = unsafe OpenProcess(DWORD(SYNCHRONIZE), false, id) {
                defer { _ = unsafe CloseHandle(grandchild) }
                let waited = unsafe WaitForSingleObject(grandchild, 5_000)
                #expect(waited == DWORD(WAIT_OBJECT_0))
            }
        }
    }
#endif
