// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DishwasherSimulator",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "DishwasherCore"),
        .executableTarget(
            name: "DishwasherSimulator",
            dependencies: ["DishwasherCore"],
            resources: [.copy("Resources")]
        ),
        .testTarget(name: "DishwasherTests", dependencies: ["DishwasherCore", "DishwasherSimulator"]),
    ],
    swiftLanguageModes: [.v5]
)
