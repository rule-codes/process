public import Process
import Synchronization
import Thread

extension Process {
    public final class Watch: Swift.Sendable {
        let write: @Sendable (Swift.String) -> Void
        let end: (@Sendable () -> Void)?
        // SAFETY: a lock, because the lines are noted from synchronous log handlers and read from the watch thread, which has no task to await an actor from.
        let recent = Mutex<[Swift.String]>([])
        // SAFETY: a lock, because the watch thread reads it while the shared executor runs nothing, so no actor could answer it.
        let open = Mutex<(next: Swift.Int, asked: [Swift.Int: (line: Swift.String, at: ContinuousClock.Instant)])>((0, [:]))
        // SAFETY: a lock, because start and stop are synchronous and swap one reference.
        let watch = Mutex<Thread.Watch?>(nil)
        // SAFETY: a lock, because the watch thread replaces it from its own callback, where nothing can await an actor.
        let early = Mutex<Thread.Watch?>(nil)

        public init(
            writing write: @escaping @Sendable (Swift.String) -> Void,
            ending end: (@Sendable () -> Void)? = nil
        ) {
            self.write = write
            self.end = end
        }
    }
}

extension Process.Watch {
    public static let limit: Swift.Duration = .seconds(60)

    public static let kept = 20

    public static let late: Swift.Duration = .seconds(10)

    public static let grown: Swift.UInt = 20 * 1_048_576
}

extension Process.Watch {
    public func start(
        every interval: Swift.Duration = .seconds(5),
        within limit: Swift.Duration = Process.Watch.limit
    ) {
        start(on: globalConcurrentExecutor, every: interval, within: limit)
    }

    public func start(
        on executor: some TaskExecutor,
        every interval: Swift.Duration = .seconds(5),
        within limit: Swift.Duration = Process.Watch.limit
    ) {
        start(on: executor, every: interval, within: limit, late: Self.late)
    }

    func start(
        on executor: some TaskExecutor,
        every interval: Swift.Duration,
        within limit: Swift.Duration,
        late: Swift.Duration
    ) {
        let watch = Thread.Watch(executor, every: interval, within: limit) { [self] waited in
            stalled(after: waited)
        }
        self.watch.withLock { $0 = watch }
        warn(executor, while: watch, after: late)
    }

    public func stop() {
        watch.withLock { watch in
            watch?.end()
            watch = nil
        }
        early.withLock { early in
            early?.end()
            early = nil
        }
    }

    func warn(_ executor: some TaskExecutor, while running: Thread.Watch, after late: Swift.Duration) {
        watch.withLock { watch in
            guard watch === running else { return }
            let next = Thread.Watch(executor, every: .seconds(1), within: late) { [self] waited in
                write("watch: the executor is \(waited) late; \(Self.usage()); \(Self.pressure())")
                warn(executor, while: running, after: late)
            }
            early.withLock { $0 = next }
        }
    }

    public func note(_ line: Swift.String) {
        recent.withLock { lines in
            lines.append(line)
            if lines.count > Self.kept { lines.removeFirst() }
        }
    }

    public func answering<Answer>(_ line: Swift.String, _ answer: () async -> Answer) async -> Answer {
        let at = ContinuousClock.now
        let number = open.withLock { open in
            open.next &+= 1
            open.asked[open.next] = (line, at)
            return open.next
        }
        defer { _ = open.withLock { $0.asked.removeValue(forKey: number) } }
        let before = Process.Usage.current
        let answered = await answer()
        guard let before, let after = Process.Usage.current,
            Self.grew(from: before, to: after) || Self.raised(from: before, to: after)
        else { return answered }
        write("memory: \(Self.change(from: before, to: after)), while answering \(line)")
        return answered
    }

    public static func measuring<Result>(
        _ step: Swift.String,
        writing write: (Swift.String) -> Void,
        body: () async -> Result
    ) async -> Result {
        let at = ContinuousClock.now
        let before = Process.Usage.current
        let result = await body()
        let took = ContinuousClock.now - at
        guard let before, let after = Process.Usage.current,
            Self.grew(from: before, to: after) || Self.raised(from: before, to: after) || Self.slow(took)
        else { return result }
        write("memory: \(step) took \(took); \(Self.change(from: before, to: after)); \(Self.pressure())")
        return result
    }

    public func report(
        every interval: Swift.Duration,
        clock: some Swift.Clock<Swift.Duration>,
        adding note: () -> Swift.String? = { nil }
    ) async {
        while !Task.isCancelled {
            let added = note().map { "; \($0)" } ?? ""
            write("process: \(Self.usage()); \(Self.memory())\(Self.pressure())\(added)")
            do { try await clock.pause(for: interval) } catch { return }
        }
    }

    func stalled(after waited: Swift.Duration) {
        let now = ContinuousClock.now
        let answered = recent.withLock { $0.suffix(5) }.joined(separator: " | ")
        let open = open.withLock { $0.asked.values.sorted { $0.at < $1.at } }.map { "\($0.line) for \(now - $0.at)" }.joined(separator: " | ")
        write(
            "watch: the executor ran no task for \(waited); the process ends so that it is started again; "
                + "\(Self.usage()); \(Self.pressure()); answered last: \(answered); still answering: \(open)"
        )
        guard let end else { Process.Exit.now(70) }
        end()
    }

    static func grew(from before: Process.Usage, to after: Process.Usage) -> Swift.Bool {
        guard let earlier = before.resident, let later = after.resident else { return false }
        return later.subtract.saturating(earlier) >= Cardinal(Self.grown)
    }

    static func slow(_ took: Swift.Duration) -> Swift.Bool { took >= Self.late }

    static func raised(from before: Process.Usage, to after: Process.Usage) -> Swift.Bool {
        guard let earlier = before.peak, let later = after.peak else { return false }
        return later > earlier
    }

    static func change(from before: Process.Usage, to after: Process.Usage) -> Swift.String {
        "resident \(mebibytes(before.resident)) to \(mebibytes(after.resident)) MiB, "
            + "at most \(mebibytes(before.peak)) to \(mebibytes(after.peak)) MiB"
    }

    static func mebibytes(_ bytes: Cardinal?) -> Swift.String {
        bytes.map { "\(Swift.UInt($0) / 1_048_576)" } ?? "unknown"
    }

    static func memory(_ memory: Process.Memory? = .current) -> Swift.String {
        guard let memory else { return "" }
        return "anonymous \(mebibytes(memory.anonymous)) MiB, of it huge pages \(mebibytes(memory.huge)) MiB, "
            + "allocator committed \(mebibytes(memory.committed)) MiB; "
    }

    static func pressure(_ pressure: Process.Pressure? = .current) -> Swift.String {
        guard let pressure else { return "pressure is not known on this platform" }
        func share(_ name: Swift.String, _ share: Process.Pressure.Share?) -> Swift.String {
            guard let share else { return "\(name) pressure unknown" }
            return "\(name) pressure \(share.some)% some, \(share.full.map { "\($0)%" } ?? "no") full"
        }
        return [share("memory", pressure.memory), share("cpu", pressure.processor), share("io", pressure.io)].joined(separator: ", ")
    }

    static func usage(_ usage: Process.Usage? = .current) -> Swift.String {
        guard let usage else { return "what the process holds is not known on this platform" }
        return "resident \(mebibytes(usage.resident)) MiB, at most \(mebibytes(usage.peak)) MiB, "
            + "\(usage.threads.map { "\($0)" } ?? "unknown") threads, "
            + "\(usage.descriptors.map { "\($0)" } ?? "unknown") open descriptors"
    }
}
