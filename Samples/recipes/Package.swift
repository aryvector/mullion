// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "recipes",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(name: "mullion", path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "recipes",
            dependencies: [.product(name: "Mullion", package: "mullion")],
            path: "Sources/recipes"
        )
    ]
)
