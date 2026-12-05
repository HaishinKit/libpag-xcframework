// swift-tools-version: 5.9
import PackageDescription

// Development manifest. Release tags use a generated URL and checksum.
let package = Package(
    name: "libpag",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "libpag", targets: ["PAG"])],
    targets: [
        .binaryTarget(name: "libpag", path: "libpag.xcframework"),
        .target(
            name: "PAG", dependencies: ["libpag"],
            resources: [.copy("PrivacyInfo.xcprivacy")],
            linkerSettings: [
                .linkedLibrary("c++"), .linkedLibrary("compression"), .linkedLibrary("iconv"),
                .linkedFramework("Foundation"), .linkedFramework("QuartzCore"),
                .linkedFramework("CoreGraphics"), .linkedFramework("CoreText"),
                .linkedFramework("CoreMedia"), .linkedFramework("CoreVideo"),
                .linkedFramework("VideoToolbox"), .linkedFramework("ImageIO"),
                .linkedFramework("UIKit", .when(platforms: [.iOS])),
                .linkedFramework("OpenGLES", .when(platforms: [.iOS])),
                .linkedFramework("Cocoa", .when(platforms: [.macOS])),
                .linkedFramework("ApplicationServices", .when(platforms: [.macOS])),
                .linkedFramework("OpenGL", .when(platforms: [.macOS]))
            ]
        )
    ]
)
