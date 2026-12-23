#if Benchmark
    public import Benchmark
    public import Process

    extension Benchmark.Probe
    where
        State == Process.Usage.Total,
        Observation == Process.Usage.Total,
        Failure == Process.Error
    {
        public static var usage: Self {
            .init(
                start: { Self.total },
                stop: { start in Self.total.map { $0.since(start) } }
            )
        }

        private static var total: Result<Process.Usage.Total, Process.Error> {
            Process.Usage.Total.current.map { .success($0) } ?? .failure(.platformUnsupported)
        }
    }
#endif
