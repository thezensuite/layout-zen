// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LayoutZen",
    platforms: [.macOS(.v14)],
    products: [.library(name: "LayoutZenModule", targets: ["LayoutZenModule"])],
    dependencies: [
        .package(url: "https://github.com/thezensuite/zen-kit.git", revision: "4eb95e10f4e1dd7498ae991f3deb5f611bd3ff14")
    ],
    targets: [
        .target(name: "LayoutZenCore", path: "Sources/Core"),
        .target(
            name: "LayoutZenModule",
            dependencies: [
                "LayoutZenCore",
                .product(name: "ZenProductEvents", package: "zen-kit"),
                .product(name: "ZenModule", package: "zen-kit"),
                .product(name: "ZenCompatibility", package: "zen-kit"),
                .product(name: "ZenSystem", package: "zen-kit"),
                .product(name: "ZenUI", package: "zen-kit")
            ],
            path: "Sources", exclude: ["Core", "Launcher"], sources: ["App", "Features", "Platform"]
        ),
        .executableTarget(
            name: "LayoutZen",
            dependencies: ["LayoutZenModule", .product(name: "ZenModule", package: "zen-kit")],
            path: "Sources/Launcher",
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "LayoutZenCoreTests", dependencies: ["LayoutZenCore"], path: "Tests/CoreTests"),
        .testTarget(name: "SettingsTests", dependencies: [
            "LayoutZenModule",
            .product(name: "ZenCompatibility", package: "zen-kit"),
            .product(name: "ZenModule", package: "zen-kit"),
            .product(name: "ZenSnapshots", package: "zen-kit"),
            .product(name: "ZenSystem", package: "zen-kit"),
            .product(name: "ZenUI", package: "zen-kit")
        ])
    ]
)
