// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ChatDeck",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "ChatDeck", targets: ["ChatDeck"])],
    targets: [
        .target(name: "ChatDeckCore"),
        .executableTarget(name: "ChatDeck", dependencies: ["ChatDeckCore"]),
        .testTarget(name: "ChatDeckCoreTests", dependencies: ["ChatDeckCore"])
    ]
)
