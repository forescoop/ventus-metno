// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "VentusMetNorway",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
        .tvOS(.v26),
        .visionOS(.v26),
        .watchOS(.v26)
    ],
    products: [
        .library(name: "VentusMetNorway", targets: ["VentusMetNorway"]),
    ],
    dependencies: [
        .package(url: "https://github.com/forescoop/ventus-core.git", branch: "dev"),
    ],
    targets: [
        .target(
            name: "VentusMetNorway",
            dependencies: [.product(name: "Ventus", package: "ventus-core")],
            path: "Sources/VentusMetNorway"),
        .testTarget(
            name: "VentusMetNorwayTests",
            dependencies: ["VentusMetNorway", .product(name: "Ventus", package: "ventus-core")],
            path: "Tests/VentusMetNorwayTests"),
    ]
)
