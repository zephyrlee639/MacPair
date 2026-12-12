// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "MacPair",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "MacPair", targets: ["MacPair"]), .executable(name: "MacPairAgent", targets: ["MacPairAgent"])],
    targets: [
        .target(name: "PairCore"),
        .executableTarget(name: "MacPair", dependencies: ["PairCore"]),
        .executableTarget(name: "MacPairAgent", dependencies: ["PairCore"]),
        .testTarget(name: "PairCoreTests", dependencies: ["PairCore"])
    ]
)
