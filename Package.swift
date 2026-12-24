// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DeskCrew",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CrewCore"),
        .executableTarget(name: "DeskCrew", dependencies: ["CrewCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "render-characters", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "CrewCoreTests", dependencies: ["CrewCore"]),
    ]
)
