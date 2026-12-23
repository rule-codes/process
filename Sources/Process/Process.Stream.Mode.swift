extension Process.Stream {

    public enum Mode: Sendable, Equatable, Hashable {

        case read

        case write

        case append
    }
}
