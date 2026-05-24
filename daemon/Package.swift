// swift-tools-version: 5.10
// SPDX-License-Identifier: AGPL-3.0-or-later
import PackageDescription

let package = Package(
    name: "Recall",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "RecallDaemon", targets: ["RecallDaemon"]),
        .executable(name: "recallctl", targets: ["recallctl"]),
        .library(name: "RecallCore", targets: ["RecallCore"]),
        .library(name: "RecallKit", targets: ["RecallKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.0.6"),
        .package(url: "https://github.com/vapor/vapor.git", from: "4.92.0"),
        .package(url: "https://github.com/apple/swift-collections.git", from: "1.1.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.5.4"),
    ],
    targets: [
        .executableTarget(
            name: "RecallDaemon",
            dependencies: ["RecallCore", "RecallKit"],
            path: "Sources/RecallDaemon"
        ),
        .executableTarget(
            name: "recallctl",
            dependencies: ["RecallCore"],
            path: "Sources/recallctl"
        ),
        .target(
            name: "RecallCore",
            dependencies: [
                "Yams",
                .product(name: "Vapor", package: "vapor"),
                .product(name: "Collections", package: "swift-collections"),
                .product(name: "Logging", package: "swift-log"),
            ],
            path: "Sources/RecallCore",
            resources: [
                .process("Migrations"),
                .copy("Resources/default_instructions.yaml"),
            ]
        ),
        .testTarget(
            name: "RecallCoreTests",
            dependencies: ["RecallCore"],
            path: "Tests/RecallCoreTests"
        ),
        .target(
            name: "RecallKit",
            path: "Sources/RecallKit"
        ),
        .testTarget(
            name: "RecallKitTests",
            dependencies: ["RecallKit"],
            path: "Tests/RecallKitTests"
        ),
    ]
)
