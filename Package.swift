// swift-tools-version: 6.0

import Foundation
import PackageDescription

let plugins = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
let testing: [SwiftSetting] =
    FileManager.default.fileExists(atPath: plugins + "/libTestingMacros.dylib")
        && !FileManager.default.fileExists(atPath: "/Applications/Xcode.app")
    ? [.unsafeFlags(["-plugin-path", plugins])] : []
let package = Package(
    name: "PulseUpdate", platforms: [.macOS(.v14)],
    products: [
        .library(name: "UpdateRadarCore", targets: ["UpdateRadarCore"]),
        .executable(name: "pulseupdate", targets: ["PulseUpdateCLI"]),
        .executable(name: "PulseUpdateGUI", targets: ["PulseUpdateApp"]),
    ],
    targets: [
        .target(name: "UpdateRadarCore"),
        .executableTarget(name: "PulseUpdateCLI", dependencies: ["UpdateRadarCore"]),
        .executableTarget(name: "PulseUpdateApp", dependencies: ["UpdateRadarCore"]),
        .testTarget(name: "UpdateRadarCoreTests", dependencies: ["UpdateRadarCore"], swiftSettings: testing),
    ]
)
