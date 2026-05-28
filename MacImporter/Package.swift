// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CalendarImporter",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/soto-project/soto.git", from: "6.8.0"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.5.0"),
    ],
    targets: [
        .executableTarget(
            name: "CalendarImporter",
            dependencies: [
                .product(name: "SotoS3", package: "soto"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Logging", package: "swift-log"),
            ]
        ),
    ]
)
