#if Benchmark && !os(Windows)
    import Benchmark
    import Process
    import Process_Current
    @testable import Process_Benchmark
    import Testing

    @Suite
    struct `Benchmark.Probe where Observation == Process.Usage.Total Tests` {
        @Test
        func `a platform that tells no usage is named as unsupported`() {
            #expect(Benchmark.Probe<Process.Usage.Total, Process.Usage.Total, Process.Error>.reading(nil) == .failure(.platformUnsupported))
        }

        @Test
        func `each measurement holds the user time of its batch`() throws {
            let plan = try Benchmark.Plan(warmup: 0, measurements: 3, batch: 1)
            let workload = Benchmark.Workload<Swift.Duration, Never>(
                setup: { .zero },
                operation: { spent in
                    guard let start = Process.Usage.Total.current else { return }
                    repeat {
                        spent = Process.Usage.Total.current?.since(start).user ?? .seconds(1)
                    } while spent < .milliseconds(5)
                },
                teardown: { _ in }
            )
            let receipt = try Benchmark.run(plan: plan, workload: workload, probe: .usage)
            #expect(receipt.measurement.values.count == 3)
            #expect(receipt.measurement.values.allSatisfy { $0.user >= .milliseconds(5) })
        }
    }
#endif
