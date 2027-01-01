import Standard_Library_Extensions_Test_Support
import Testing

@testable import Process

enum `Process.Spawn Tests` {}

extension `Process.Spawn Tests` {
    @Suite
    struct `Edge Case` {

        @Test(.hang)
        func `A simple token with no whitespace or quotes passes through unchanged`() {
            #expect(Process.Spawn._quoteWindowsCommandLineArgument("hello") == "hello")
            #expect(
                Process.Spawn._quoteWindowsCommandLineArgument("C:\\Windows\\System32\\cmd.exe")
                    == "C:\\Windows\\System32\\cmd.exe"
            )
        }

        @Test(.hang)
        func `An argument containing a space is wrapped in quotes rather than naively space-joined`() {

            #expect(Process.Spawn._quoteWindowsCommandLineArgument("two words") == "\"two words\"")
        }

        @Test(.hang)
        func `An empty argument is quoted so it still occupies its own argv slot`() {
            #expect(Process.Spawn._quoteWindowsCommandLineArgument("") == "\"\"")
        }

        @Test(.hang)
        func `An embedded double quote is escaped, not passed through raw`() {

            #expect(
                Process.Spawn._quoteWindowsCommandLineArgument("say \"hi\"") == "\"say \\\"hi\\\"\""
            )
        }

        @Test(.hang)
        func `A quote or a backslash that carries a combining mark is escaped like a plain one`() {
            #expect(Process.Spawn._quoteWindowsCommandLineArgument("a\"\u{301}b") == "\"a\\\"\u{301}b\"")
            #expect(Process.Spawn._quoteWindowsCommandLineArgument("a \\\u{301}\\") == "\"a \\\u{301}\\\\\"")
        }

        @Test(.hang)
        func `Each white space that parts a command line asks for quotes, and a carriage return only with its line feed`() {
            for space in ["\t", "\n", "\u{0B}", " ", "\r\n"] {
                #expect(Process.Spawn._quoteWindowsCommandLineArgument("a\(space)") == "\"a\(space)\"")
            }
            #expect(Process.Spawn._quoteWindowsCommandLineArgument("a\u{08}\u{0C}") == "a\u{08}\u{0C}")
        }

        @Test(.hang)
        func `A trailing backslash run is doubled before the closing quote`() {

            #expect(Process.Spawn._quoteWindowsCommandLineArgument("a\\ b\\") == "\"a\\ b\\\\\"")
        }

        @Test(.hang)
        func `A backslash run immediately before an embedded quote is doubled-plus-one, then the quote is escaped`() {

            #expect(Process.Spawn._quoteWindowsCommandLineArgument("a\\\"b") == "\"a\\\\\\\"b\"")
        }

        @Test(.hang)
        func `A backslash run not adjacent to a quote is left literal`() {

            #expect(
                Process.Spawn._quoteWindowsCommandLineArgument("C:\\Program Files\\App")
                    == "\"C:\\Program Files\\App\""
            )
        }

        @Test(.hang)
        func `The executable token itself is quoted when it contains a space, not just the arguments`() {

            #expect(
                Process.Spawn._quoteWindowsCommandLineArgument("C:\\Program Files\\App\\app.exe")
                    == "\"C:\\Program Files\\App\\app.exe\""
            )
        }
    }
}
