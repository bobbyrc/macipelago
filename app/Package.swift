// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Pallago",
  platforms: [.macOS(.v14)],
  targets: [
    .target(name: "PallagoCore"),
    .executableTarget(
      name: "Pallago",
      dependencies: ["PallagoCore"]
    ),
    .testTarget(
      name: "PallagoCoreTests",
      dependencies: ["PallagoCore"]
    ),
  ]
)
