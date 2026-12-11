// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Macipelago",
  platforms: [.macOS(.v14)],
  targets: [
    .target(name: "MacipelagoCore"),
    .executableTarget(
      name: "Macipelago",
      dependencies: ["MacipelagoCore"],
      swiftSettings: [
        // Command Line Tools ships no SwiftUI macro plugin (@State is a macro in this SDK); borrow Xcode's. Remove once the Xcode toolchain is selected.
        .unsafeFlags(["-plugin-path", "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"])
      ]
    ),
    .testTarget(
      name: "MacipelagoCoreTests",
      dependencies: ["MacipelagoCore"],
      swiftSettings: [
        // Command Line Tools does not always pass Swift Testing's macro plugin path; without this `swift test` fails to build about half the time.
        .unsafeFlags(["-plugin-path", "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"])
      ]
    ),
  ]
)
