# process

Use this package when your Swift program needs to run another program and wait for it, optionally capturing what it prints or giving it a time limit, on macOS, Linux and Windows alike.

Class: composition.

Licence: AGPL 3.0 only, or the [commercial licence](https://rule.codes/licence), from €1,000 a year.

## Install

- `.package(url: "https://github.com/rule-codes/process", branch: "main")`
- `.product(name: "Process", package: "process")`
- `.product(name: "Process Interface", package: "process")`

## Products

- `Process` (library)
- `Process Interface` (library)

## Traits

- `Interface`
- `IO`

## Platforms

- macOS 27
- iOS 27
- tvOS 27
- watchOS 27
- visionOS 27

## Streams

Each of `stdin`, `stdout` and `stderr` of a `Process.Spawn.Configuration` is a `Process.Stream`:

| Case | Effect | Where |
| --- | --- | --- |
| `.inherit` | the parent's own | all streams |
| `.pipe` | collected into the `Process.Output` | `stdout`, `stderr`; not `spawn` |
| `.null` | the null device | all streams |
| `.descriptor(.init(descriptor))` | a descriptor you lend; it stays open for you | all streams |
| `.file(path, .read / .write / .append)` | a file; a relative path is resolved against the parent's working directory | all streams |
| `.bytes([UInt8])` | written while the output is read; a child that stops reading early is no failure | `stdin` |
| `.stdout` | joined to standard output, in the order written | `stderr` |

A case a stream cannot take throws `.streamPolicyUnsupported`. `run`, `output(of:)` (trait `IO`) and `spawn` take them; on Windows only `.inherit` and `.pipe` are taken, and the others throw the same error. A file that cannot be opened throws `.open`.

`limit` bounds the bytes collected from each stream. A child that writes more is stopped as after a timeout, the output holds the first `limit` bytes and names the stream in `overflowed`, and `succeeded` is false.

## Stopping a program

A program that reaches its `timeout`, or whose task is cancelled while it awaits `Process.Spawn.output(of:)` (trait `IO`), is asked to stop with SIGTERM and killed after its `grace`, 5 seconds unless set. A `grace` of zero kills at once. The call returns only once the program has ended, so a timeout may take `timeout` plus `grace`; the output then says `expired`. A cancelled call throws `Process.Error.cancelled`.

With `group: .own` the program leads a process group of its own and the whole group is stopped. Ctrl-C in the terminal then no longer reaches it.

On Windows there is no such signal: a timeout ends the program and everything it started at once, and `grace` and `group` have no effect.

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

### Process_Interface

- `Process.Program` (struct)
- `Process.Running` (struct)
- `Process.Running.Interface` (protocol)

## Operations

### `Process.Program`

- `run(_:in:streams:)`

### `Process.Running`

- `callAsFunction(_:)`
