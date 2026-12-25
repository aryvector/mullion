// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "trip",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(name: "mullion", path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "trip",
            dependencies: [.product(name: "Mullion", package: "mullion")],
            path: "Sources/trip"
        )
    ]
)
