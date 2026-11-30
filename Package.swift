// swift-tools-version: 5.5
import PackageDescription

let package = Package(
    name: "AltTabForMac",
    platforms: [.macOS(.v12)],
    targets: [
        .target(name: "ChromePreviewTransport"),
        .executableTarget(name: "AltTabForMac", dependencies: ["ChromePreviewTransport"]),
        .executableTarget(name: "ChromePreviewHost", dependencies: ["ChromePreviewTransport"]),
        .executableTarget(name: "AltTabLoginHelper")
    ]
)
