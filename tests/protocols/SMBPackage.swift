// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VidraneSMBChecks",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/amosavian/AMSMB2.git", exact: "4.0.3")
    ],
    targets: [
        .executableTarget(name: "SMBIntegration", dependencies: [
            .product(name: "AMSMB2", package: "AMSMB2")
        ], path: "Sources")
    ]
)
