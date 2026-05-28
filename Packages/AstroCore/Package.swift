// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AstroCore",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "AstroCore", targets: ["AstroCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/LebJe/TOMLKit.git", from: "0.6.0"),
    ],
    targets: [
        .target(
            name: "AstroCore",
            dependencies: [
                .product(name: "TOMLKit", package: "TOMLKit"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "AstroCoreTests",
            dependencies: ["AstroCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
