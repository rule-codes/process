#if IO && !os(Windows)

    import Testing
    @testable import Process

    extension Process.Spawn.Child.Ending {
        @Suite
        struct Test {
            typealias Ending = Process.Spawn.Child.Ending

            @Test
            func `the first event that asks the child to stop terminates it, and the next leaves it its time`() {
                var ending = Ending(draining: 1)
                #expect(ending.take(.limit) == .terminate)
                #expect(ending.take(.cancelled) == .none)
                #expect(ending.expired)
                #expect(ending.failure == .cancelled)
                #expect(ending.take(.overdue) == .kill)
                #expect(ending.take(.exited(nil)) == .kill)
                #expect(ending.complete)
            }

            @Test
            func `a limit after the exit kills what is left and does not expire`() {
                var ending = Ending(draining: 1)
                #expect(ending.take(.exited(nil)) == .none)
                #expect(!ending.complete)
                #expect(!ending.lingering)
                #expect(ending.take(.limit) == .kill)
                #expect(!ending.expired)
            }

            @Test
            func `a limit after a cancellation does not expire`() {
                var ending = Ending(draining: 0)
                #expect(ending.take(.cancelled) == .terminate)
                #expect(ending.take(.limit) == .none)
                #expect(!ending.expired)
            }

            @Test
            func `a stream past its limit lingers after the exit until it has settled`() {
                var ending = Ending(draining: 2)
                #expect(ending.take(.drained(.stderr, .success(.init(bytes: [1], overflowed: true)))) == .terminate)
                #expect(ending.overflowed == .stderr)
                #expect(ending.stderr == [1])
                #expect(!ending.lingering)
                #expect(ending.take(.exited(nil)) == .kill)
                #expect(ending.lingering)
                #expect(ending.take(.settled) == .leave)
                #expect(ending.take(.cancelled) == .none)
                #expect(ending.failure == nil)
                #expect(ending.take(.drained(.stdout, .success(.init(bytes: [2])))) == .none)
                #expect(ending.stdout == [2])
                #expect(ending.complete)
                #expect(!ending.lingering)
            }

            @Test
            func `a wait or a feed that fails kills the child`() {
                var exited = Ending(draining: 1)
                #expect(exited.take(.exited(.platformUnsupported)) == .kill)
                #expect(exited.complete)
                var fed = Ending(draining: 1)
                #expect(fed.take(.fed(.capture(.EINVAL))) == .kill)
                #expect(fed.failure == .capture(.EINVAL))
                #expect(fed.draining == 0)
                #expect(fed.take(.fed(nil)) == .none)
            }

            @Test
            func `a stream that could not be drained kills the child and keeps the first failure`() {
                var ending = Process.Spawn.Child.Ending(draining: 2)
                let first = ending.take(.drained(.stdout, .failure(.platformUnsupported)))
                _ = ending.take(.drained(.stderr, .failure(.unrecognizedStatus)))

                guard case .kill = first else {
                    Issue.record("expected the child to be killed, got \(first)")
                    return
                }
                guard case .platformUnsupported = ending.failure else {
                    Issue.record("expected the first failure, got \(Swift.String(describing: ending.failure))")
                    return
                }
            }
        }
    }

#endif
