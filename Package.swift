// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "Mullion",
    defaultLocalization: "en",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "Mullion", targets: ["Mullion"])
    ],
    targets: [
        // The target's folder is the package's top folder, so that tokens.json and fonts/ exist once,
        // for readers of the spec and as the library's resources.
        .target(
            name: "Mullion",
            path: ".",
            exclude: [
                "Tests", "Demo", "Samples", "docs", "LICENSE", "README.md", "CHANGELOG.md", "SPEC.md", "CONTROLS.md",
                "public-api.txt",
            ],
            sources: ["Sources/Mullion"],
            // The strings table lies beside the code, not in it: inside the sources it is read for symbols only
            // and never reaches the bundle.
            resources: [.copy("tokens.json"), .copy("fonts"), .process("Sources/Strings")],
            swiftSettings: strict
        ),
        .executableTarget(name: "demo", dependencies: ["Mullion"], path: "Demo/demo", swiftSettings: strict),
        // The reference pictures are read from the source folder by the tests; they are not built into anything.
        // One page of 1,000 controls in a process of its own, for the memory lines of the budget tests.
        .executableTarget(name: "thousand", dependencies: ["Mullion"], path: "Tests/thousand", swiftSettings: strict),
        .testTarget(
            name: "MullionTests", dependencies: ["Mullion", "thousand"], path: "Tests/MullionTests",
            exclude: ["Pictures"], swiftSettings: strict),
    ]
)
