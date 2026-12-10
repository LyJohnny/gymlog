// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GymCore",
    platforms: [.iOS("26.0"), .watchOS("26.0"), .macOS("15.0")],
    products: [.library(name: "GymCore", targets: ["GymCore"])],
    targets: [
        .target(name: "GymCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "GymCoreTests", dependencies: ["GymCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
