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
- `Process.Error` (enum)
- `Process.Exit` (enum)
- `Process.Handle` (struct)
- `Process.Output` (struct)
- `Process.Output.Overflow` (struct)
- `Process.Pressure` (struct)
- `Process.Pressure.Share` (struct)
- `Process.Reader` (class)
- `Process.Spawn` (enum)
- `Process.Spawn.Configuration` (struct)
- `Process.Spawn.Executable` (enum)
- `Process.Spawn.Group` (enum)
- `Process.Status` (enum)
- `Process.Stream` (enum)
- `Process.Stream.Descriptor` (struct)
- `Process.Stream.Mode` (enum)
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
