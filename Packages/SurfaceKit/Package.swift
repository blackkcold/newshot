// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SurfaceKit",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "SurfaceKit",
            targets: ["SurfaceKit"]
        )
    ],
    dependencies: [
        .package(path: "../CaptureCore"),
        .package(path: "../SharedKit"),
    ],
    targets: [
        .target(
            name: "SurfaceKit",
            dependencies: ["CaptureCore", "SharedKit"],
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency"),
                .enableUpcomingFeature("ExistentialAny"),
            ]
        ),
        .testTarget(
            name: "SurfaceKitTests",
            dependencies: ["SurfaceKit", "CaptureCore", "SharedKit"]
        ),
    ]
)
