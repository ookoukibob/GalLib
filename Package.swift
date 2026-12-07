// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GalLib",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "GalLib", targets: ["GalLib"])],
    targets: [.executableTarget(name: "GalLib", path: "Sources/GalLib")]
)
