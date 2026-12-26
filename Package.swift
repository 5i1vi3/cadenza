// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Cadenza",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "CadenzaCore"),
        .executableTarget(name: "Cadenza", dependencies: ["CadenzaCore"]),
        .testTarget(name: "CadenzaCoreTests", dependencies: ["CadenzaCore"]),
    ]
)
