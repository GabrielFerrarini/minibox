// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MiniBox",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "MiniBoxCore", targets: ["MiniBoxCore"]),
        .library(name: "SnapShotTool", targets: ["SnapShotTool"]),
        .executable(name: "MiniBox", targets: ["MiniBoxApp"])
    ],
    targets: [
        .target(
            name: "MiniBoxCore",
            path: "Sources/MiniBoxCore",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .target(
            name: "SnapShotTool",
            dependencies: ["MiniBoxCore"],
            path: "Sources/SnapShotTool",
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .executableTarget(
            name: "MiniBoxApp",
            dependencies: ["MiniBoxCore", "SnapShotTool"],
            path: "Sources/MiniBoxApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "MiniBoxTests",
            dependencies: ["MiniBoxCore", "SnapShotTool"],
            path: "Tests/MiniBoxTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
