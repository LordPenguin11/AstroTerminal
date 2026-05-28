// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AstroKit",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "AstroKit", targets: ["AstroKit"]),
    ],
    dependencies: [
        .package(path: "../AstroCore"),
    ],
    targets: [
        .target(
            name: "AstroKit",
            dependencies: [
                .product(name: "AstroCore", package: "AstroCore"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "AstroKitTests",
            dependencies: ["AstroKit"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
