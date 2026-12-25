// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "tasks",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(name: "mullion", path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "tasks",
            dependencies: [.product(name: "Mullion", package: "mullion")],
            path: "Sources/tasks",
            swiftSettings: [.treatAllWarnings(as: .error)]
        )
    ]
)
