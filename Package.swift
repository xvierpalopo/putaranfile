// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PutaranFile",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DonutCore"),
        .executableTarget(name: "PutaranFile", dependencies: ["DonutCore"]),
        .testTarget(name: "DonutCoreTests", dependencies: ["DonutCore"]),
    ]
)
