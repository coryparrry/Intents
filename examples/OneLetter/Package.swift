// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OneLetter",
    platforms: [.macOS(.v26)],
    targets: [.testTarget(name: "RefundTests")]
)
