// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacPhotosClean",
    defaultLocalization: "vi",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "MacPhotosCore",
            targets: ["MacPhotosCore"]
        ),
        .executable(
            name: "MacPhotosClean",
            targets: ["MacPhotosClean"]
        )
    ],
    targets: [
        .target(
            name: "MacPhotosCore",
            path: "Sources/MacPhotosCore",
            linkerSettings: [
                .linkedFramework("Photos"),
                .linkedFramework("Vision"),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("ImageIO"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreML"),
                .linkedFramework("Accelerate"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "MacPhotosClean",
            dependencies: ["MacPhotosCore"],
            path: "Sources/MacPhotosClean"
        ),
        .testTarget(
            name: "MacPhotosCoreTests",
            dependencies: ["MacPhotosCore"],
            path: "Tests/MacPhotosCoreTests"
        )
    ]
)
