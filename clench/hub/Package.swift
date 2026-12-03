// swift-tools-version:5.9
// ClenchHub: the friendly Mac hub window for the Clench Control Bands, built on ClenchCore.
// STATUS: written in a container without a Swift toolchain. NOT yet compiled.
//   cd clench/hub && swift run ClenchHub
import PackageDescription

let package = Package(
    name: "ClenchHub",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../core")],
    targets: [
        .executableTarget(
            name: "ClenchHub",
            dependencies: [.product(name: "ClenchCore", package: "core")]
        ),
    ]
)
