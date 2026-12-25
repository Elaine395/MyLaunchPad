// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MyLaunchPad",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "MyLaunchPad", targets: ["MyLaunchPad"])],
    targets: [
        .executableTarget(name: "MyLaunchPad"),
        .testTarget(name: "MyLaunchPadTests", dependencies: ["MyLaunchPad"])
    ]
)
