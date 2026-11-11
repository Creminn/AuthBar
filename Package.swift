// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "AuthBar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AuthBar", swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
