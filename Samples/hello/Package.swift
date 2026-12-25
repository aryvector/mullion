// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "hello",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(name: "mullion", path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "hello",
            dependencies: [.product(name: "Mullion", package: "mullion")],
            path: "Sources/hello"
        )
    ]
)
