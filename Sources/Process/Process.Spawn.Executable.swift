extension Process.Spawn {

    @frozen public enum Executable: Sendable {}
}

extension Process.Spawn.Executable {

    public static func resolve(
        _ executable: Swift.String
    ) throws(Process.Error) -> Swift.String {
        if _containsSeparator(executable) {
            return executable
        }
        if let resolved = _searchPath(executable) {
            return resolved
        }
        throw .executableNotFound(executable)
    }

    @usableFromInline
    internal static func _splitSearchList(_ list: Swift.String) -> [Substring] {
        list.split(separator: _listSeparator, omittingEmptySubsequences: false)
    }
}

extension Process.Spawn.Executable {

    public static func directories(in list: Swift.String) -> [Swift.Substring] {
        _splitSearchList(list)
    }
}

#if !os(Windows)

    internal import Path
    internal import Kernel

    extension Process.Spawn.Executable {
        internal static var _listSeparator: Character { ":" }
        internal static func _containsSeparator(_ executable: Swift.String) -> Bool {
            executable.contains("/")
        }
        internal static func _environmentNamesMatch(_ key: Substring, _ name: Swift.String) -> Bool {
            key == name
        }
        internal static func _searchPath(_ name: Swift.String) -> Swift.String? {
            guard let path = _environmentValue("PATH") else { return nil }
            return _search(name, in: path)
        }
        internal static func _search(_ name: Swift.String, in list: Swift.String) -> Swift.String? {
            for directory in _splitSearchList(list) {
                let candidate: Swift.String
                if directory.isEmpty {
                    candidate = name
                } else if directory.hasSuffix("/") {
                    candidate = Swift.String(directory) + name
                } else {
                    candidate = Swift.String(directory) + "/" + name
                }
                if _isExecutableFile(candidate) {
                    return candidate
                }
            }
            return nil
        }
        internal static func _isExecutableFile(_ candidate: Swift.String) -> Bool {
            let stats: ISO.`9945`.Kernel.File.Stats
            do throws(Path.String.Error<ISO.`9945`.Kernel.File.Stats.Error>) {
                stats = try Path.scope(candidate) {
                    (
                        view: borrowing Path.Borrowed
                    ) throws(ISO.`9945`.Kernel.File.Stats.Error)
                        -> ISO.`9945`.Kernel.File.Stats in
                    try ISO.`9945`.Kernel.File.Stats.get(path: view)
                }
            } catch {
                return false
            }
            guard stats.type == .regular else { return false }
            let anyExecute: ISO.`9945`.Kernel.File.Permissions =
                .ownerExecute | .groupExecute | .otherExecute
            return (stats.permissions & anyExecute) != .none
        }
    }

#endif

#if os(Windows)

    internal import Windows_Kernel_File

    extension Process.Spawn.Executable {

        @usableFromInline
        internal static var _listSeparator: Character { ";" }

        @usableFromInline
        internal static let _defaultExtensions: [Substring] = [".COM", ".EXE", ".BAT", ".CMD"]

        @usableFromInline
        internal static func _containsSeparator(_ executable: Swift.String) -> Bool {
            executable.utf16.contains { unit in

                unit == 0x5C || unit == 0x2F || unit == 0x3A
            }
        }

        @usableFromInline
        internal static func _environmentNamesMatch(_ key: Substring, _ name: Swift.String) -> Bool {
            key.count == name.count && key.uppercased() == name.uppercased()
        }

        @usableFromInline
        internal static func _searchPath(_ name: Swift.String) -> Swift.String? {
            guard let path = _environmentValue("PATH") else { return nil }
            return _search(name, in: path)
        }

        package static func resolve(
            _ executable: Swift.String,
            in list: Swift.String
        ) throws(Process.Error) -> Swift.String {
            if _containsSeparator(executable) {
                return executable
            }
            if let resolved = _search(executable, in: list) {
                return resolved
            }
            throw .executableNotFound(executable)
        }

        private static func _search(_ name: Swift.String, in list: Swift.String) -> Swift.String? {
            let extensions = _extensions()

            let hasExtension = name.utf16.contains(0x2E)
            for directory in _splitSearchList(list) where !directory.isEmpty {
                let base: Swift.String
                if directory.hasSuffix("\\") || directory.hasSuffix("/") {
                    base = Swift.String(directory) + name
                } else {
                    base = Swift.String(directory) + "\\" + name
                }
                if hasExtension, _isExecutableFile(base) {
                    return base
                }
                for ext in extensions {
                    let candidate = base + ext
                    if _isExecutableFile(candidate) {
                        return candidate
                    }
                }
            }
            return nil
        }

        @usableFromInline
        internal static func _extensions() -> [Substring] {
            guard let pathext = _environmentValue("PATHEXT") else {
                return _defaultExtensions
            }
            let entries = _splitSearchList(pathext).filter { !$0.isEmpty }
            return entries.isEmpty ? _defaultExtensions : entries
        }

        @usableFromInline
        internal static func _isExecutableFile(_ candidate: Swift.String) -> Bool {
            var units: [UInt16] = Array(candidate.utf16)
            units.append(0)
            return units.withUnsafeBufferPointer {
                (buffer: UnsafeBufferPointer<UInt16>) -> Bool in
                guard let base = buffer.baseAddress else { return false }
                guard let attributes = unsafe Microsoft.Windows32.Kernel.File.getAttributes(path: base)
                else {
                    return false
                }
                return !attributes.contains(.directory)
            }
        }
    }

#endif
