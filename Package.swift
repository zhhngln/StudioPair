// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StudioPair",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "StudioPairCore", targets: ["StudioPairCore"]),
        .executable(name: "StudioPair", targets: ["StudioPair"])
    ],
    targets: [
        .target(
            name: "StudioPairCore",
            path: "Sources/StudioPairCore"
        ),
        .executableTarget(
            name: "StudioPair",
            dependencies: ["StudioPairCore"],
            path: "Sources/StudioPair",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("IOKit")
            ]
        ),
        .testTarget(
            name: "StudioPairCoreTests",
            dependencies: ["StudioPairCore"],
            path: "Tests/StudioPairCoreTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
