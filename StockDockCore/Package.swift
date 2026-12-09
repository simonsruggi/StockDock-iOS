// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "StockDockCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "StockDockCore", targets: ["StockDockCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-protobuf.git", from: "1.28.0"),
    ],
    targets: [
        .target(
            name: "StockDockCore",
            dependencies: [
                .product(name: "SwiftProtobuf", package: "swift-protobuf"),
            ]
        ),
    ]
)
