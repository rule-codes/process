import Process
import Testing

@Suite
struct `Process.Output Tests` {
    static func output(
        _ status: Process.Status,
        stdout: Swift.String? = nil,
        stderr: Swift.String? = nil
    ) -> Process.Output {
        .init(status: status, stdout: stdout.map { Array($0.utf8) }, stderr: stderr.map { Array($0.utf8) })
    }

    @Test
    func `only a zero exit with all of its output succeeded`() {
        var output = Self.output(.exited(code: 0))
        #expect(output.succeeded)
        output.overflowed = .stderr
        #expect(!output.succeeded)
        #expect(!Self.output(.exited(code: 1)).succeeded)
        #expect(!Self.output(.signaled(signal: 9)).succeeded)
    }

    @Test
    func `the end is told in words, and only a signal that ended it counts as one`() {
        #expect(Self.output(.exited(code: 3)).exit == "exit status 3")
        #expect(Self.output(.signaled(signal: 9)).exit == "ended by signal 9")
        #expect(Self.output(.stopped(signal: 19)).exit == "stopped by signal 19")
        #expect(Self.output(.signaled(signal: 9)).signaled)
        #expect(!Self.output(.stopped(signal: 19)).signaled)
    }

    @Test
    func `streams that were not captured read as empty text`() {
        let output = Self.output(.exited(code: 0))
        #expect([output.output, output.error, output.said, output.tail] == ["", "", "", ""])
    }

    @Test
    func `what was said leaves out a stream of white space`() {
        #expect(Self.output(.exited(code: 0), stdout: " \n", stderr: "\nwarning \n").said == "warning")
    }

    @Test
    func `the tail holds the last fifteen lines, the errors before the output`() {
        let lines = (1...16).map { "\($0)\n" }.joined()
        let expected = (3...16).map { "\($0)" }.joined(separator: "\n") + "\nlast"
        #expect(Self.output(.exited(code: 0), stdout: "last\n", stderr: lines).tail == expected)
    }
}
