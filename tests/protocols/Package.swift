// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VidraneProtocolChecks",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/orlandos-nl/Citadel.git", exact: "0.11.0"),
        .package(url: "https://github.com/Joannis/swift-nio-ssh.git", exact: "0.3.2"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.32.0"),
    ],
    targets: [
        .executableTarget(
            name: "SFTPIntegration",
            dependencies: [
                .product(name: "Citadel", package: "Citadel"),
                .product(name: "NIOSSH", package: "swift-nio-ssh"),
                .product(name: "NIO", package: "swift-nio"),
            ],
            path: "Sources"
        )
    ]
)
