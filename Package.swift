// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MyLaunchpad",
    platforms: [.macOS("15.0")],
    targets: [
        .executableTarget(name: "MyLaunchpad", path: "Sources/MyLaunchpad")
    ]
)
