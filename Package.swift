// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AccessMac",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AccessKit", targets: ["AccessKit"]),
        .executable(name: "AccessMac", targets: ["AccessMac"]),
    ],
    targets: [
        .target(name: "AccessKit", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "AccessMac", dependencies: ["AccessKit"]),
        .testTarget(name: "AccessKitTests", dependencies: ["AccessKit"]),
    ]
)
