// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlusAPI",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "PlusAPI",
            targets: ["PlusAPI"]
        )
    ],
    targets: [
        .target(
            name: "PlusAPI",
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency"),
                .enableUpcomingFeature("ExistentialAny"),
            ]
        ),
        .testTarget(
            name: "PlusAPITests",
            dependencies: ["PlusAPI"]
        ),
    ]
)
