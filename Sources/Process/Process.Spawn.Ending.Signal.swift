#if os(Windows)
    extension Process.Spawn.Ending {

        public enum Signal: Sendable, Equatable, Hashable {

            case close

            case interrupt
        }
    }
#endif
