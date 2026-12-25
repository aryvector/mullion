// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "budget",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(name: "mullion", path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "budget",
            dependencies: [.product(name: "Mullion", package: "mullion")],
            path: "Sources/budget"
        )
    ]
)
