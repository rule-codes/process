extension Process.Spawn {

    public enum Group: Sendable, Equatable {

        case inherited

        case own
    }
}
