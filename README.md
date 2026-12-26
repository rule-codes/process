# process

Use this package when your Swift program needs to run another program and wait for it, optionally capturing what it prints or giving it a time limit, on macOS, Linux and Windows alike.

Class: composition.

Licence: AGPL 3.0 only, or the [commercial licence](https://rule.codes/licence), from €1,000 a year.

## Install

- `.package(url: "https://github.com/rule-codes/process", branch: "main")`
- `.product(name: "Process", package: "process")`
- `.product(name: "Process Current", package: "process")`
- `.product(name: "Process Interface", package: "process")`, which needs `traits: ["Interface"]` on the `.package` line
- `.product(name: "Process Benchmark", package: "process")`, which needs `traits: ["Benchmark"]` on the `.package` line

Module `Async` here has the same name as the one of vapor/core; to use both, write:

`.product(name: "Async", package: "core", moduleAliases: ["Async": "VaporAsync"])`

Module `Either` here has the same name as the one of pointfreeco/swift-prelude; to use both, write:

`.product(name: "Either", package: "swift-prelude", moduleAliases: ["Either": "PointFreeEither"])`

Module `Lazy` here has the same name as the one of guillermomuntaner/Burritos; to use both, write:

`.product(name: "Burritos", package: "Burritos", moduleAliases: ["Lazy": "BurritosLazy"])`

Module `Path` here has the same name as the one of mxcl/path.swift; to use both, write:

`.product(name: "Path", package: "path.swift", moduleAliases: ["Path": "MXPath"])`

Module `Path` here has the same name as the one of mxcl/swift-sh, and no alias is known to build both into one app.

Module `Storage` here has the same name as the one of supabase/supabase-swift; to use both, write:

`.product(name: "Storage", package: "supabase-swift", moduleAliases: ["Storage": "SupabaseStorage"])`

Module `Tagged` here has the same name as the one of pointfreeco/swift-tagged; to use both, write:

`.product(name: "Tagged", package: "swift-tagged", moduleAliases: ["Tagged": "PointFreeTagged"])`

Module `XML` here has the same name as the one of apple/swift-mmio, and no alias is known to build both into one app.

## Products

- `Process` (library)
- `Process Current` (library)
- `Process Interface` (library)
- `Process Benchmark` (library)

## Traits

- `Interface`
- `IO`
- `Benchmark`

## Platforms

- macOS 27
- iOS 27
- tvOS 27
- watchOS 27
- visionOS 27

## Interface

### Process

- `Process` (enum)
- `Process.Child` (struct)
- `Process.Child.Control` (class)
- `Process.Error` (enum)
- `Process.Handle` (struct)
- `Process.Output` (struct)
- `Process.Output.Overflow` (struct)
- `Process.Spawn` (enum)
- `Process.Spawn.Bytes` (struct)
- `Process.Spawn.Configuration` (struct)
- `Process.Spawn.Ending` (struct)
- `Process.Spawn.Ending.Step` (struct)
- `Process.Spawn.Executable` (enum)
- `Process.Spawn.Finished` (struct)
- `Process.Spawn.Group` (enum)
- `Process.Spawn.Lookup` (enum)
- `Process.Status` (enum)
- `Process.Stream` (enum)
- `Process.Stream.Descriptor` (struct)
- `Process.Stream.Mode` (enum)

### Process_Current

- `Process.Exit` (enum)
- `Process.Pressure` (struct)
- `Process.Pressure.Share` (struct)
- `Process.Usage` (struct)
- `Process.Usage.Bytes` (struct)
- `Process.Usage.Faults` (struct)
- `Process.Usage.Switches` (struct)
- `Process.Usage.Total` (struct)
- `Process.Watch` (class)

### Process_Interface

- `Process.Program` (struct)
- `Process.Running` (struct)
- `Process.Running.Interface` (protocol)

## Operations

### `Process.Running`

- `callAsFunction(_:)`
