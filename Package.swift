// swift-tools-version:5.10
// MIT License - Copyright (c) fintonlabs.com
import PackageDescription

let package = Package(
    name: "Assemble",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "AssembleCore"),
        .executableTarget(name: "Assemble", dependencies: ["AssembleCore"]),
        .testTarget(name: "AssembleCoreTests", dependencies: ["AssembleCore"]),
    ]
)
