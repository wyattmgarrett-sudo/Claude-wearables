// swift-tools-version:5.9
// ClenchCore: pure logic for the Clench Control Bands (no Bluetooth, no UI), so it can be
// unit tested and shared by the macOS hub and the iPhone app.
// STATUS: written in a container without a Swift toolchain. NOT yet compiled.
// The same logic is specified and tested in ../sim/clench_logic.py.
import PackageDescription

let package = Package(
    name: "ClenchCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "ClenchCore", targets: ["ClenchCore"]),
        .executable(name: "clench-sim", targets: ["clench-sim"]),
    ],
    targets: [
        .target(name: "ClenchCore"),
        .executableTarget(name: "clench-sim", dependencies: ["ClenchCore"]),
        .testTarget(name: "ClenchCoreTests", dependencies: ["ClenchCore"]),
    ]
)
