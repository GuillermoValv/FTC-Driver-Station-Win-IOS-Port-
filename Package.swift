// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FtcRobocolCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "FtcRobocolCore",
            targets: ["FtcRobocolCore"]
        ),
    ],
    targets: [
        .target(
            name: "FtcRobocolCore",
            path: "Sources/FtcRobocolCore"
        ),
        .testTarget(
            name: "FtcRobocolCoreTests",
            dependencies: ["FtcRobocolCore"],
            path: "Tests/FtcRobocolCoreTests"
        ),
    ]
)
