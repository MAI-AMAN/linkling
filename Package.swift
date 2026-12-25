// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Linkling",
    platforms: [.macOS("26.0")],
    targets: [.executableTarget(name: "Linkling", swiftSettings: [.swiftLanguageMode(.v5)])]
)
