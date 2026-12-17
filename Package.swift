// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NuoiEmCleaner",
    defaultLocalization: "vi",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "NuoiEmCore",
            targets: ["NuoiEmCore"]
        ),
        .executable(
            name: "NuoiEmCleaner",
            targets: ["NuoiEmCleaner"]
        )
    ],
    targets: [
        .target(
            name: "NuoiEmCore",
            path: "Sources/NuoiEmCore",
            linkerSettings: [
                .linkedFramework("Photos"),
                .linkedFramework("Vision"),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("ImageIO"),
                .linkedFramework("AVFoundation"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "NuoiEmCleaner",
            dependencies: ["NuoiEmCore"],
            path: "Sources/NuoiEmCleaner"
        ),
        .testTarget(
            name: "NuoiEmCoreTests",
            dependencies: ["NuoiEmCore"],
            path: "Tests/NuoiEmCoreTests"
        )
    ]
)
