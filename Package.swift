// swift-tools-version: 6.2
import PackageDescription

// VaultKit — the photo-library client as a self-contained SPM: Connect transport,
// a small engine, and the UI. Talks to mvVault (Connect/protobuf). A host
// (VaultLab, or a production app) adds a thin wrapper that supplies identity + a token.
//
// Mirrors GarageKit's shape: the kit never owns login — the host injects a
// `tokenProvider`. Swift 6 strict concurrency from line one.
let package = Package(
    name: "VaultKit",
    platforms: [.iOS(.v26)], // iOS-only
    products: [
        .library(name: "VaultKit", targets: ["VaultKit"]),
    ],
    dependencies: [
        // The generated code comes from protoc-gen-swift 1.38.1 and
        // protoc-gen-connect-swift 1.2.3 (mvVault's buf.gen.swift.yaml), so the
        // runtimes must be at least those versions.
        .package(url: "https://github.com/connectrpc/connect-swift", from: "1.2.3"),
        .package(url: "https://github.com/apple/swift-protobuf", from: "1.38.1"),
    ],
    targets: [
        .target(
            name: "VaultKit",
            dependencies: [
                .product(name: "Connect", package: "connect-swift"),
                .product(name: "SwiftProtobuf", package: "swift-protobuf"),
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "VaultKitTests",
            dependencies: ["VaultKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
