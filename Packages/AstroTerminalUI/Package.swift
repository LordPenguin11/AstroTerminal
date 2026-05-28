// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AstroTerminalUI",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "AstroTerminalUI", targets: ["AstroTerminalUI"]),
    ],
    dependencies: [
        .package(path: "../AstroCore"),
        .package(path: "../AstroKit"),
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.2.0"),
    ],
    targets: [
        .target(
            name: "AstroTerminalUI",
            dependencies: [
                .product(name: "AstroCore", package: "AstroCore"),
                .product(name: "AstroKit", package: "AstroKit"),
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "AstroTerminalUITests",
            dependencies: [
                "AstroTerminalUI",
                .product(name: "AstroCore", package: "AstroCore"),
                .product(name: "AstroKit", package: "AstroKit"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
