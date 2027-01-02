// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "process",
    platforms: [
        .macOS(.v27),
        .iOS(.v27),
        .tvOS(.v27),
        .watchOS(.v27),
        .visionOS(.v27),
    ],
    products: [
        .library(name: "Process", targets: ["Process"]),
        .library(name: "Process Current", targets: ["Process Current"]),
        .library(name: "Process Interface", targets: ["Process Interface"]),
        .library(name: "Process Interface Test Support", targets: ["Process Interface Test Support"]),
        .library(name: "Process Benchmark", targets: ["Process Benchmark"]),
    ],
    traits: [
        .trait(name: "Interface", description: "Process Interface: running a program as a contract, answered by a spawn or by a value a test made"),
        .trait(name: "IO", description: "Waiting for a process without a thread, on the shared event actor of Thread Event"),
        .trait(name: "Benchmark", description: "Process Benchmark: a benchmark probe of what the process used, over Benchmark"),
    ],
    dependencies: [
        .package(url: "https://github.com/rule-codes/string", branch: "main"),
        .package(
            url: "https://github.com/rule-codes/thread",
            branch: "main",
            traits: [
                .trait(name: "Event", condition: .when(traits: ["IO"])),
                .trait(name: "Completion", condition: .when(traits: ["IO"])),
            ]
        ),
        .package(
            url: "https://github.com/rule-codes/path",
            branch: "main"
        ),
        .package(url: "https://github.com/rule-codes/kernel", branch: "main"),
        .package(url: "https://github.com/rule-codes/linux-kernel", branch: "main"),
        .package(url: "https://github.com/rule-codes/apple-darwin", branch: "main"),
        .package(url: "https://github.com/rule-codes/benchmark", branch: "main"),
        .package(url: "https://github.com/rule-codes/error", branch: "main"),
        .package(url: "https://github.com/rule-codes/either", branch: "main"),
        .package(url: "https://github.com/rule-codes/posix", branch: "main"),
        .package(url: "https://github.com/rule-codes/windows", branch: "main"),
        .package(url: "https://github.com/rule-codes/iso-9899", branch: "main", traits: ["String"]),
        .package(url: "https://github.com/rule-codes/iso-9945", branch: "main"),
        .package(url: "https://github.com/rule-codes/interface", branch: "main"),
        .package(url: "https://github.com/rule-codes/byte", branch: "main"),
        .package(url: "https://github.com/rule-codes/cardinal", branch: "main"),
        .package(url: "https://github.com/rule-codes/clock", branch: "main"),
        .package(url: "https://github.com/rule-codes/stream", branch: "main"),
        .package(url: "https://github.com/rule-codes/standard-library-extensions", branch: "main"),
        .package(url: "https://github.com/rule-codes/product", branch: "main", traits: ["Macro"]),
    ],
    targets: [
        .target(
            name: "Process",
            dependencies: [
                .product(name: "Kernel", package: "kernel"),
                .product(name: "Kernel Event", package: "kernel"),
                .product(name: "String", package: "string"),
                .product(name: "Path", package: "path"),

                .product(
                    name: "POSIX Kernel File",
                    package: "posix",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux])
                ),
                .product(
                    name: "ISO 9945 Kernel Poll",
                    package: "iso-9945",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux])
                ),
                .product(
                    name: "Windows Kernel Process",
                    package: "windows",
                    condition: .when(platforms: [.windows])
                ),
                .product(
                    name: "Windows Kernel File",
                    package: "windows",
                    condition: .when(platforms: [.windows])
                ),
                .product(
                    name: "Windows Kernel Thread",
                    package: "windows",
                    condition: .when(platforms: [.windows])
                ),
                .product(
                    name: "Apple Darwin Kernel",
                    package: "apple-darwin",
                    condition: .when(platforms: [.macOS])
                ),
                .product(name: "Cardinal", package: "cardinal"),
                .product(name: "ISO 9899 String", package: "iso-9899"),
                .product(name: "Standard Library Extensions", package: "standard-library-extensions"),
                .product(name: "Thread Event", package: "thread", condition: .when(traits: ["IO"])),
                .product(name: "Thread Event Stream", package: "thread", condition: .when(traits: ["IO"])),
                .product(name: "Either", package: "either", condition: .when(traits: ["IO"])),
                .product(name: "Byte", package: "byte", condition: .when(platforms: [.windows], traits: ["IO"])),
                .product(name: "Thread Completion", package: "thread", condition: .when(platforms: [.windows], traits: ["IO"])),
                .product(
                    name: "Thread Completion Stream",
                    package: "thread",
                    condition: .when(platforms: [.windows], traits: ["IO"])
                ),
            ],
            path: "Sources/Process"
        ),
        .target(
            name: "Process Current",
            dependencies: [
                .target(name: "Process"),
                .product(
                    name: "POSIX Kernel Process",
                    package: "posix",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux])
                ),
                .product(
                    name: "Windows Kernel Process",
                    package: "windows",
                    condition: .when(platforms: [.windows])
                ),
                .product(
                    name: "Linux Kernel Process",
                    package: "linux-kernel",
                    condition: .when(platforms: [.linux])
                ),
                .product(
                    name: "Apple Darwin Kernel Process",
                    package: "apple-darwin",
                    condition: .when(platforms: [.macOS])
                ),
                .product(
                    name: "ISO 9945 Kernel System",
                    package: "iso-9945",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux])
                ),
                .product(name: "Error", package: "error"),
                .product(name: "Thread", package: "thread"),
                .product(name: "Product Macro", package: "product"),
            ]
        ),
        .target(
            name: "Process Interface",
            dependencies: [
                .target(name: "Process"),
                .product(name: "Interface", package: "interface", condition: .when(traits: ["Interface"])),
                .product(name: "Path", package: "path", condition: .when(traits: ["Interface"])),
            ]
        ),
        .target(
            name: "Process Benchmark",
            dependencies: [
                .target(name: "Process"),
                .target(name: "Process Current"),
                .product(name: "Benchmark", package: "benchmark", condition: .when(traits: ["Benchmark"])),
            ]
        ),
        .target(
            name: "Process Interface Test Support",
            dependencies: [
                .target(name: "Process"),
                .target(name: "Process Interface"),
            ],
            path: "Tests/Support"
        ),
        .testTarget(
            name: "Process Benchmark Tests",
            dependencies: [
                .target(name: "Process Benchmark"),
                .target(name: "Process"),
                .target(name: "Process Current"),
                .product(name: "Benchmark", package: "benchmark", condition: .when(traits: ["Benchmark"])),
            ]
        ),
        .testTarget(
            name: "Process Tests",
            dependencies: [
                .target(name: "Process"),
                .target(name: "Process Current"),
                .target(name: "Process Interface"),
                .target(name: "Process Interface Test Support"),
                .product(name: "Path", package: "path"),
                .product(name: "Thread", package: "thread"),
                .product(name: "Thread Event Stream", package: "thread", condition: .when(traits: ["IO"])),
                .product(
                    name: "Thread Completion Stream",
                    package: "thread",
                    condition: .when(platforms: [.windows], traits: ["IO"])
                ),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["IO"])),
                .product(name: "Clock Concurrency", package: "clock"),
                .product(name: "Either", package: "either", condition: .when(traits: ["IO"])),
                .product(name: "Stream", package: "stream", condition: .when(traits: ["IO"])),
                .product(name: "Stream Test Support", package: "stream", condition: .when(traits: ["IO"])),
                .product(
                    name: "Windows Kernel Process",
                    package: "windows",
                    condition: .when(platforms: [.windows])
                ),
                .product(
                    name: "Windows Kernel Thread",
                    package: "windows",
                    condition: .when(platforms: [.windows])
                ),
                .product(
                    name: "ISO 9945 C Library",
                    package: "iso-9945",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux])
                ),
                .product(
                    name: "ISO 9945",
                    package: "iso-9945",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux])
                ),
                .product(
                    name: "ISO 9945 Kernel Process",
                    package: "iso-9945",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux])
                ),
                .product(
                    name: "POSIX Kernel File",
                    package: "posix",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux])
                ),
                .product(name: "Standard Library Extensions Test Support", package: "standard-library-extensions"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)

for target in package.targets where ![.system, .binary, .plugin, .macro].contains(target.type) {
    target.swiftSettings =
        (target.swiftSettings ?? []) + [
            .strictMemorySafety(),
            .enableUpcomingFeature("ExistentialAny"),
            .enableUpcomingFeature("InternalImportsByDefault"),
            .enableUpcomingFeature("MemberImportVisibility"),
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            .enableUpcomingFeature("InferIsolatedConformances"),
            .enableExperimentalFeature("Lifetimes"),
            .treatAllWarnings(as: .error),
        ]
}
