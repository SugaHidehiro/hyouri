// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AmanojakuCore",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "AmanojakuCore", targets: ["AmanojakuCore"]),
        .executable(name: "CoreChecks", targets: ["CoreChecks"]),
    ],
    targets: [
        .target(name: "AmanojakuCore"),
        .executableTarget(name: "CoreChecks", dependencies: ["AmanojakuCore"]),
        .testTarget(
            name: "AmanojakuCoreTests", dependencies: ["AmanojakuCore", "CoreChecks"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
