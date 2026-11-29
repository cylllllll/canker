// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ChargerKit",
    defaultLocalization: "en",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "A2687Protocol", targets: ["A2687Protocol"]),
        .library(name: "ChargerKit", targets: ["ChargerKit"]),
    ],
    targets: [
        .target(name: "A2687Protocol"),
        .target(name: "ChargerKit", dependencies: ["A2687Protocol"]),
        .testTarget(name: "A2687ProtocolTests", dependencies: ["A2687Protocol"]),
        .testTarget(name: "ChargerKitTests", dependencies: ["ChargerKit"]),
    ],
    swiftLanguageModes: [.v6]
)
