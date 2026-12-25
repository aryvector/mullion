// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "panels",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(name: "mullion", path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "panels",
            dependencies: [.product(name: "Mullion", package: "mullion")],
            path: "Sources/panels"
        )
    ]
)
