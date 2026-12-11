// swift-tools-version: 6.4

import PackageDescription

/// Pure course analysis: GPX import, elevation processing, climb detection,
/// render-line simplification and terrain height grids. No UI frameworks.
let package = Package(
    name: "CourseCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CourseCore",
            targets: ["CourseCore"]
        )
    ],
    targets: [
        .target(
            name: "CourseCore"
        ),
        .testTarget(
            name: "CourseCoreTests",
            dependencies: ["CourseCore"]
        )
    ]
)
