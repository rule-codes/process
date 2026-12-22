#if !os(Windows)

    import Testing
    @testable import Process

    @Suite
    struct `A child's environment` {
        @Test
        func `is written as name=value entries in name order`() {
            #expect(Process.Spawn._flattenEnvironment(["B": "2", "A": "1"]) == ["A=1", "B=2"])
        }
    }

#endif
