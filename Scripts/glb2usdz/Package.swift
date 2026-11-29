// swift-tools-version: 6.0
// Converts Charker's Draco-compressed A2687.glb into the USDZ the app bundles:
//   cd Scripts/glb2usdz && swift run -c release glb2usdz <A2687.glb> <A2687.usdz>
// Textures are written next to the output first so the exporter can pack them.
import PackageDescription

let package = Package(
    name: "glb2usdz",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/warrenm/GLTFKit2.git", exact: "0.5.15"),
        .package(url: "https://github.com/warrenm/DracoSwift.git", exact: "1.5.7"),
    ],
    targets: [
        .target(
            name: "CharkerDraco",
            dependencies: [
                .product(name: "GLTFKit2", package: "GLTFKit2"),
                .product(name: "DracoSwift", package: "DracoSwift"),
            ],
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "glb2usdz",
            dependencies: ["CharkerDraco", .product(name: "GLTFKit2", package: "GLTFKit2")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
