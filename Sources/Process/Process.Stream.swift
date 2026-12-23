public import Path

extension Process {

    public enum Stream: Sendable, Equatable, Hashable {

        case inherit

        case pipe

        case null

        case descriptor(Process.Stream.Descriptor)

        case file(Path::Path, Process.Stream.Mode)

        case bytes([UInt8])

        case stdout
    }
}
