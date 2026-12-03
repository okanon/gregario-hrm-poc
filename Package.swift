// swift-tools-version: 6.0
// Language mode is pinned to Swift 5 to avoid strict-concurrency errors
// around CoreBluetooth delegates in this PoC.

import PackageDescription

let package = Package(
    name: "GregarioHRM",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "hrm-sim", targets: ["HRMSimulator"]),
        .executable(name: "hrm-relay", targets: ["HRMRelay"]),
    ],
    targets: [
        .target(
            name: "HRMCore",
            path: "Sources/HRMCore"
        ),
        .executableTarget(
            name: "HRMSimulator",
            dependencies: ["HRMCore"],
            path: "Sources/HRMSimulator"
        ),
        .executableTarget(
            name: "HRMRelay",
            dependencies: ["HRMCore"],
            path: "Sources/HRMRelay"
        ),
        .testTarget(
            name: "HRMCoreTests",
            dependencies: ["HRMCore"],
            path: "Tests/HRMCoreTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
