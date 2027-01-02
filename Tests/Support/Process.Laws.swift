#if Interface
    public import Process
    public import Process_Interface

    extension Process {
        public enum Laws {}
    }

    extension Process.Laws {

        public static func captures(
            _ running: some Process.Running.Interface,
            onlyWhatIsAskedBy configuration: Process.Spawn.Configuration
        ) throws(Process.Error) -> Bool {
            let output = try running(configuration)
            return captures(
                output.stdout,
                overflowed: output.overflowed.contains(.stdout),
                of: configuration.stdout,
                within: configuration.limit
            )
                && captures(
                    output.stderr,
                    overflowed: output.overflowed.contains(.stderr),
                    of: configuration.stderr,
                    within: configuration.limit
                )
        }

        public static func ends(
            _ running: some Process.Running.Interface,
            asAskedBy configuration: Process.Spawn.Configuration
        ) throws(Process.Error) -> Bool {
            let output = try running(configuration)
            if case .stopped = output.status { return false }
            return !output.expired || configuration.timeout != nil
        }

        private static func captures(
            _ bytes: [UInt8]?,
            overflowed: Bool,
            of stream: Process.Stream,
            within limit: Cardinal?
        ) -> Bool {
            guard let bytes else { return !overflowed }
            guard stream == .pipe else { return false }
            guard let limit else { return !overflowed }
            let count = Cardinal(counting: bytes)
            return overflowed ? count == limit : count <= limit
        }
    }
#endif
