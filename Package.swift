// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MiniBox",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "MiniBoxCore", targets: ["MiniBoxCore"]),
        .library(name: "MiniBoxCatalog", targets: ["MiniBoxCatalog"]),
        .library(name: "SnapShotTool", targets: ["SnapShotTool"]),
        .library(name: "PrismTool", targets: ["PrismTool"]),
        .executable(name: "MiniBox", targets: ["MiniBoxApp"])
    ],
    targets: [
        .target(
            name: "MiniBoxCore",
            path: "Sources/MiniBoxCore",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ScreenCaptureKit")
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
        .target(
            name: "PrismTool",
            dependencies: ["MiniBoxCore"],
            path: "Sources/PrismTool",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("WebKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices")
            ]
        ),
        .target(
            name: "MiniBoxCatalog",
            dependencies: [
                "MiniBoxCore",
                "SnapShotTool",
                "PrismTool"
            ],
            path: "Sources/MiniBoxCatalog"
        ),
        .executableTarget(
            name: "MiniBoxApp",
            dependencies: [
                "MiniBoxCore",
                "MiniBoxCatalog",
                "SnapShotTool",
                "PrismTool"
            ],
            path: "Sources/MiniBoxApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "MiniBoxTests",
            dependencies: [
                "MiniBoxCore",
                "MiniBoxCatalog",
                "SnapShotTool",
                "PrismTool"
            ],
            path: "Tests/MiniBoxTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
