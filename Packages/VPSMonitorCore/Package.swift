// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "VPSMonitorCore",
    defaultLocalization: "zh-Hans",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "VPSMonitorCore", targets: ["VPSMonitorCore"])
    ],
    targets: [
        .target(
            name: "VPSMonitorCore",
            path: "Sources/VPSMonitorCore"
        ),
        .testTarget(
            name: "VPSMonitorCoreTests",
            dependencies: ["VPSMonitorCore"],
            path: "Tests/VPSMonitorCoreTests"
        )
    ]
)
