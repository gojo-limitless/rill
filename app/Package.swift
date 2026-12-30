// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Rill",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Rill", targets: ["Rill"])
    ],
    targets: [
        .executableTarget(
            name: "Rill",
            path: "Sources/Rill",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices")
            ]
        )
    ]
)
