// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Macipelago",
  platforms: [.macOS(.v14)],
  targets: [
    .target(name: "MacipelagoCore"),
    .executableTarget(
      name: "Macipelago",
      dependencies: ["MacipelagoCore"]
    ),
    .testTarget(
      name: "MacipelagoCoreTests",
      dependencies: ["MacipelagoCore"]
    ),
  ]
)
