// swift-tools-version: 6.4
import PackageDescription

/// Compile the actual app view-model sources for deterministic macOS regression tests.
let package = Package(
    name: "RunScapeARChecks",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "Packages/Domain"),
        .package(path: "Packages/DataLayer")
    ],
    targets: [
        .target(
            name: "LibraryState",
            dependencies: [
                .product(name: "Domain", package: "Domain"),
                .product(name: "DataLayer", package: "DataLayer")
            ],
            path: "Apps/RunScapeAR/RunScapeAR/Features/Routes/ViewModels",
            sources: [
                "RoutesViewModel.swift", "LibraryActivity.swift", "StravaDisplayError.swift",
                "RouteDetailViewModel.swift"
            ]
        ),
        .target(
            name: "HealthAccessState",
            dependencies: [.product(name: "DataLayer", package: "DataLayer")],
            path: "Apps/RunScapeAR/RunScapeAR/Features/Settings/ViewModels"
        ),
        .testTarget(
            name: "HealthAccessStateTests",
            dependencies: ["HealthAccessState"],
            path: "Tests/HealthAccessStateTests"
        ),
        .testTarget(name: "LibraryStateTests", dependencies: ["LibraryState"], path: "Tests/LibraryStateTests")
    ]
)
