import Process
import Process_Current
import Testing

#if os(macOS) || os(Linux)
    import ISO_9945_C_Library
#endif

@Suite
struct `Process.Usage.Total Tests` {
    typealias Total = Process.Usage.Total

    static func total(_ value: UInt, storage: Process.Usage.Bytes? = nil) -> Total {
        let count = Cardinal(value)
        return Total(
            user: .seconds(Int64(value)),
            system: .milliseconds(Int64(value)),
            faults: .init(minor: count, major: count),
            switches: .init(voluntary: count, involuntary: count),
            storage: storage
        )
    }

    @Test
    func `the difference is taken field by field`() {
        let bytes = { (value: UInt) in Process.Usage.Bytes(read: Cardinal(value), written: Cardinal(value)) }
        let difference = Self.total(7, storage: bytes(9)).since(Self.total(3, storage: bytes(4)))
        #expect(difference == Self.total(4, storage: bytes(5)))
    }

    @Test
    func `a field that one reading lacks is absent from the difference`() {
        let bytes = Process.Usage.Bytes(read: .zero, written: .zero)
        #expect(Self.total(7, storage: bytes).since(Self.total(3)).storage == nil)
        #expect(Self.total(7).since(Self.total(3, storage: bytes)).storage == nil)
    }

    @Test
    func `readings in the wrong order differ by nothing`() {
        #expect(Self.total(3).since(Self.total(7)) == Self.total(0))
    }

    @Test
    func `an earlier reading below zero counts as none, at the largest times too`() {
        let longest = Swift.Duration(_high: .max, low: .max)
        var later = Self.total(0)
        later.user = longest
        later.system = .seconds(2)
        var earlier = Self.total(0)
        earlier.user = .zero - longest
        earlier.system = .seconds(-1)
        #expect(later.since(earlier).user == longest)
        #expect(later.since(earlier).system == .seconds(2))
    }

    #if os(macOS) || os(Linux)
        @Test
        func `two readings never go down`() throws {
            var earlier = try #require(Total.current)
            for _ in 0..<100 {
                let later = try #require(Total.current)
                #expect(later.user >= earlier.user)
                #expect(later.system >= earlier.system)
                #expect(later.faults.minor >= earlier.faults.minor)
                #expect(later.faults.major >= earlier.faults.major)
                #expect(later.switches.voluntary >= earlier.switches.voluntary)
                #if os(Linux)
                    #expect(later.switches.involuntary >= earlier.switches.involuntary)
                #endif
                let (stored, before) = (try #require(later.storage), try #require(earlier.storage))
                #expect(stored.read >= before.read)
                #expect(stored.written >= before.written)
                earlier = later
            }
        }

        @Test(.bug("https://github.com/rule-codes/Issues/issues/421"))
        func `waiting raises the voluntary switches`() throws {
            let before = try #require(Total.current)
            #expect(usleep(2_000) == 0)
            #expect(try #require(Total.current).since(before).switches.voluntary > .zero)
        }

        @Test
        func `a flushed write raises the bytes written to storage`() throws {
            let name = "process-usage-\(getpid()).tmp"
            let count = 1_048_576
            let before = try #require(Total.current)
            let file = unsafe open(name, O_CREAT | O_EXCL | O_WRONLY, 0o600)
            try #require(file >= 0)
            defer {
                close(file)
                unsafe unlink(name)
            }
            let bytes = [UInt8](repeating: 0xA5, count: count)
            #expect(unsafe write(file, bytes, count) == count)
            #expect(fsync(file) == 0)
            let spent = try #require(Total.current).since(before)
            #expect(UInt(try #require(spent.storage).written) >= UInt(count))
            #if os(Linux)
                #expect(UInt(try #require(spent.calls).written) >= UInt(count))
            #else
                #expect(spent.calls == nil)
            #endif
        }
    #endif
}
