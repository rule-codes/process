#if os(macOS) || os(Linux)

    import Process
    import Process_Current
    import Testing

    @Suite
    struct `Process.Usage Tests` {
        @Test
        func `holds memory, a thread and the standard descriptors`() throws {
            let usage = try #require(Process.Usage.current)
            let resident = try #require(usage.resident)

            #expect(resident > .zero)
            #expect(try #require(usage.peak) >= resident)
            #expect(try #require(usage.virtual) >= resident)
            #expect(try #require(usage.threads) >= Cardinal(UInt(1)))
            #expect(try #require(usage.descriptors) >= Cardinal(UInt(3)))
        }

        @Test
        func `touching new memory raises the resident size`() throws {
            let count = 64 * 1_048_576
            let before = try #require(Process.Usage.current)
            let region = UnsafeMutableRawBufferPointer.allocate(byteCount: count, alignment: 4096)
            defer { unsafe region.deallocate() }
            for offset in stride(from: 0, to: count, by: 4096) {
                unsafe region.storeBytes(of: 1, toByteOffset: offset, as: UInt8.self)
            }
            let after = try #require(Process.Usage.current)
            let half = UInt(count / 2)
            #expect(UInt(try #require(after.resident)) >= UInt(try #require(before.resident)) + half)
            #expect(UInt(try #require(after.virtual)) >= UInt(try #require(before.virtual)) + half)
        }

        @Test
        func `children that ended have their own total and peak`() throws {
            let before = try #require(Process.Usage.children)
            let output = try Process.Spawn.run(
                .init(
                    executable: "/bin/sh",
                    arguments: ["-c", "i=0; while [ $i -lt 100000 ]; do i=$((i+1)); done"]
                )
            )
            #expect(output.status == .exited(code: 0))
            let after = try #require(Process.Usage.children)
            #expect(after.total.user > before.total.user)
            #expect(after.total.faults.minor > before.total.faults.minor)
            #expect(try #require(after.peak) > .zero)
            #expect(after.resident == nil)
            #expect(after.virtual == nil)
            #expect(after.threads == nil)
            #expect(after.descriptors == nil)
            #expect(after.total.storage == nil)
            #expect(after.total.calls == nil)
        }

        @Test
        func `pressure is read with at least one resource, or not at all`() {
            if let pressure = Process.Pressure.current {
                #expect(pressure.memory != nil || pressure.processor != nil || pressure.io != nil)
            }
        }

        #if os(Linux)
            @Test
            func `the pressure on memory is known exactly where the system tells it`() throws {
                let told = try Process.Spawn.run(
                    .init(executable: "/bin/cat", arguments: ["/proc/pressure/memory"], stdout: .pipe, stderr: .null)
                )
                #expect((Process.Pressure.current?.memory != nil) == told.output.hasPrefix("some "))
            }
        #endif
    }

#endif
