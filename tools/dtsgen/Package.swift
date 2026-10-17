// swift-tools-version: 6.0
//
// dtsgen: generates the Swift half of docs/hammerspoon.d.ts from the JSExport
// protocols, by reading the Swift syntax tree (SwiftSyntax) instead of
// matching regular expressions. See proposals/architecture-ast-docs-pipeline.

import PackageDescription

let package = Package(
    name: "dtsgen",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax.git", from: "604.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "dtsgen",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax"),
            ]
        ),
        // `swift test --package-path tools/dtsgen`
        .testTarget(
            name: "dtsgenTests",
            dependencies: [
                "dtsgen",
                .product(name: "SwiftParser", package: "swift-syntax"),
            ]
        ),
    ]
)
