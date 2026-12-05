// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "grab-select",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "GrabSelectCore", targets: ["GrabSelectCore"]),
        .executable(name: "grab-select", targets: ["grab-select"]),
    ],
    targets: [
        .target(
            name: "GrabSelectCore"
        ),
        .executableTarget(
            name: "grab-select",
            dependencies: ["GrabSelectCore"]
        ),
        .testTarget(
            name: "GrabSelectCoreTests",
            dependencies: ["GrabSelectCore"]
        ),
    ]
)
