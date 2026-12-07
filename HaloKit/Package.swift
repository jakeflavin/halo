// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HaloKit",
    platforms: [.macOS(.v26)],
    products: [.library(name: "HaloKit", targets: ["HaloKit"])],
    targets: [
        .target(name: "HaloKit"),
        .testTarget(name: "HaloKitTests", dependencies: ["HaloKit"]),
    ]
)
