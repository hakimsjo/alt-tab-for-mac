// swift-tools-version: 5.5
import PackageDescription

let package = Package(
    name: "AltTabForMac",
    platforms: [.macOS(.v12)],
    targets: [
        .executableTarget(name: "AltTabForMac"),
        .executableTarget(name: "AltTabLoginHelper")
    ]
)
