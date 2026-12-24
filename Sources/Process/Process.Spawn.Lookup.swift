extension Process.Spawn {

    public enum Lookup: Sendable, Equatable, Hashable {

        case caller

        case child
    }
}
