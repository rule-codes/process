#if os(Linux)

    import Testing
    import Process

    @Suite
    struct `What the running process uses` {
        @Test
        func `holds memory, a thread and the standard descriptors`() throws {
            let usage = try #require(Process.Usage.current)

            #expect(usage.resident > 0)
            #expect(usage.peak >= usage.resident)
            #expect(usage.threads >= 1)
            #expect(usage.descriptors >= 3)
        }

        @Test
        func `pressure is read with at least one resource, or not at all`() {
            if let pressure = Process.Pressure.current {
                #expect(pressure.memory != nil || pressure.processor != nil || pressure.io != nil)
            }
        }
    }

#endif
