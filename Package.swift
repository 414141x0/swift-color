// swift-tools-version: 6.4

import PackageDescription

let settings: [SwiftSetting] = [
    .enableExperimentalFeature("Lifetimes"), .enableUpcomingFeature("InternalImportsByDefault"), .swiftLanguageMode(.v6), .strictMemorySafety(),
]

let package = Package(
    name: "swift-color",
    platforms: [.macOS("27.0"), .iOS("27.0"), .tvOS("27.0"), .watchOS("27.0"), .visionOS("27.0")],
    products: [.library(name: "ColorKit", targets: ["ColorKit"]), .library(name: "ColorKitGPU", targets: ["ColorKitGPU"])],
    dependencies: [
        .package(url: "https://github.com/414141x0/swift-simd.git", from: "0.3.1"),
        .package(url: "https://github.com/414141x0/swift-gpu.git", .upToNextMinor(from: "0.6.0")),
    ],
    targets: [
        .target(name: "ColorKit", dependencies: [.product(name: "SIMDKit", package: "swift-simd")], swiftSettings: settings),
        .target(name: "ColorKitGPU", dependencies: ["ColorKit", .product(name: "GPU", package: "swift-gpu")], swiftSettings: settings),
        .testTarget(name: "ColorKitTests", dependencies: ["ColorKit", "ColorKitGPU", .product(name: "GPUMetal", package: "swift-gpu")], resources: [.copy("Files")], swiftSettings: settings),
    ]
)
