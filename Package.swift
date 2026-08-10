// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MijiaLocal",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MijiaLocal", targets: ["MijiaLocal"]),
        .executable(name: "MijiaLocalWidget", targets: ["MijiaLocalWidget"])
    ],
    targets: [
        .executableTarget(
            name: "MijiaLocal",
            path: "Sources/MijiaLocal"
        ),
        .executableTarget(
            name: "MijiaLocalWidget",
            path: "Sources/MijiaLocalWidget"
        ),
        .testTarget(
            name: "MijiaLocalTests",
            dependencies: ["MijiaLocal"],
            path: "Tests/MijiaLocalTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
