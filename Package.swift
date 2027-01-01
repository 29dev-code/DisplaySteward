// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DisplaySteward",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "DisplayStewardCore", targets: ["DisplayStewardCore"]),
        .executable(name: "DisplaySteward", targets: ["DisplaySteward"]),
        .executable(name: "steward", targets: ["steward"]),
    ],
    targets: [
        .target(
            name: "DisplayStewardCore",
            path: "Sources/DisplayStewardCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
            ]
        ),
        .executableTarget(
            name: "DisplaySteward",
            dependencies: ["DisplayStewardCore"],
            path: "Sources/DisplaySteward",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .executableTarget(
            name: "steward",
            dependencies: ["DisplayStewardCore"],
            path: "Sources/steward"
        ),
        .testTarget(
            name: "DisplayStewardCoreTests",
            dependencies: ["DisplayStewardCore"],
            path: "Tests/DisplayStewardCoreTests"
        ),
    ],
    swiftLanguageVersions: [.v5]
)
