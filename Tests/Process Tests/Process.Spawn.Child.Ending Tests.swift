#if IO && !os(Windows)

    import Testing
    @testable import Process

    extension Process.Spawn.Child.Ending {
        @Suite
        struct Test {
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
