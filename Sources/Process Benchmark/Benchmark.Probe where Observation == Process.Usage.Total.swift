#if Benchmark
    public import Benchmark
    public import Process
    public import Process_Current

    extension Benchmark.Probe
    where
        State == Process.Usage.Total,
        Observation == Process.Usage.Total,
        Failure == Process.Error
    {
        public static var usage: Self {
            .init(
                start: { Self.reading(.current) },
                stop: { start in Self.reading(.current).map { $0.since(start) } }
            )
        }

        static func reading(_ total: Process.Usage.Total?) -> Result<Process.Usage.Total, Process.Error> {
            total.map { .success($0) } ?? .failure(.platformUnsupported)
        }
    }
#endif
