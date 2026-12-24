#if !os(Windows)

    internal import Kernel
    internal import Path

    extension Process.Spawn {

        internal static func _environment(_ configuration: Configuration) -> [[UInt8]: [UInt8]]? {
            guard configuration.bytes.environment != nil || !configuration.changes.isEmpty else { return nil }

            var environment: [[UInt8]: [UInt8]] = [:]
            if let whole = configuration.bytes.environment {
                for (name, value) in whole { environment[Swift.Array(name.utf8)] = value }
            } else {
                var inherited = Kernel.Environment.entries()
                while let entry = inherited.next() {
                    environment[_copy(entry.name)] = _copy(entry.value)
                }
            }
            for (name, value) in configuration.changes { environment[Swift.Array(name.utf8)] = value }
            return environment
        }

        private static func _copy(_ bytes: Swift.Span<UInt8>) -> [UInt8] {
            var copy: [UInt8] = []
            copy.reserveCapacity(bytes.count)
            for index in bytes.indices { copy.append(bytes[index]) }
            return copy
        }

        internal static func _flattenEnvironment(_ environment: [[UInt8]: [UInt8]]) -> [[UInt8]] {
            environment.sorted { $0.key.lexicographicallyPrecedes($1.key) }.map { name, value in
                name + [UInt8(ascii: "=")] + value
            }
        }

        internal static func _spawnVector(
            _ configuration: Configuration,
            environment: [[UInt8]: [UInt8]]?
        ) throws(Process.Error) -> [[UInt8]] {
            let resolved: Swift.String
            if configuration.lookup == .child, let environment,
                !Executable._containsSeparator(configuration.executable)
            {
                let list = environment[Swift.Array("PATH".utf8)].map { Swift.String(decoding: $0, as: UTF8.self) }
                guard let list, let found = Executable._search(configuration.executable, in: list) else {
                    throw .executableNotFound(configuration.executable)
                }
                resolved = found
            } else {
                resolved = try Executable.resolve(configuration.executable)
            }
            let first = configuration.name ?? Swift.Array(configuration.executable.utf8)
            return [Swift.Array(resolved.utf8), first] + configuration.bytes.arguments
        }

        internal static func _spawnVectorIndex(_ index: Int) -> Int {
            index == 0 ? 0 : index - 1
        }

        internal static func _withPointers(
            to vector: [[UInt8]],
            _ environment: [[UInt8]]?,
            _ body: (
                UnsafePointer<UnsafePointer<Path.Char>?>,
                UnsafePointer<UnsafePointer<Path.Char>?>?
            ) throws(Process.Error) -> ISO.`9945`.Kernel.Process.ID
        ) throws(Process.Error) -> ISO.`9945`.Kernel.Process.ID {
            var storage: [Path.Char] = []
            var offsets: [Int] = []
            for string in vector + (environment ?? []) {
                offsets.append(storage.count)
                storage.append(contentsOf: string)
                storage.append(0)
            }

            let outcome: Result<ISO.`9945`.Kernel.Process.ID, Process.Error> = storage.withUnsafeBufferPointer { bytes in
                guard let base = bytes.baseAddress else {
                    preconditionFailure("the vector holds at least the path")
                }
                var pointers: [UnsafePointer<Path.Char>?] = unsafe offsets.map { unsafe base + $0 }
                unsafe pointers.insert(nil, at: vector.count)
                unsafe pointers.append(nil)
                return pointers.withUnsafeBufferPointer { table in
                    guard let start = table.baseAddress else {
                        preconditionFailure("a vector ends with nil")
                    }
                    do throws(Process.Error) {
                        return unsafe .success(
                            try body(start, environment == nil ? nil : start + vector.count + 1)
                        )
                    } catch {
                        return .failure(error)
                    }
                }
            }
            return try outcome.get()
        }
    }

#endif
