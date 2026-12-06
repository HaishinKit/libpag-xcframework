// swift-tools-version: 5.9
import PackageDescription

// Development manifest. Release tags use a generated URL and checksum.
let package = Package(
    name: "libpag",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "libpag", targets: ["PAG"])],
    targets: [
        .binaryTarget(name: "libpag", url: "https://github.com/HaishinKit/libpag-xcframework/releases/download/v4.5.106/libpag.xcframework.zip", checksum: "e117e7634be9916f956ad4cab7c9f60a7c9a015b486b7c600eb85fada015a06b"),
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
