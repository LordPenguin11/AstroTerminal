// swift-tools-version: 6.0
//
// Root workspace manifest. `swift build` here builds all three sub-packages
// transitively via the `AstroTerminalWorkspace` aggregation target.
//
// The macOS app target (Task 01b) lives in `Apps/AstroTerminal/` and links
// the sub-packages directly — it does NOT import `AstroTerminalWorkspace`.
import PackageDescription

let package = Package(
    name: "AstroTerminal",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "AstroTerminalWorkspace", targets: ["AstroTerminalWorkspace"]),
    ],
    dependencies: [
        .package(path: "Packages/AstroCore"),
        .package(path: "Packages/AstroKit"),
        .package(path: "Packages/AstroTerminalUI"),
    ],
    targets: [
        .target(
            name: "AstroTerminalWorkspace",
            dependencies: [
                .product(name: "AstroCore", package: "AstroCore"),
                .product(name: "AstroKit", package: "AstroKit"),
                .product(name: "AstroTerminalUI", package: "AstroTerminalUI"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
