// swift-tools-version: 6.0
import PackageDescription

// One arm64 executable, built with Command Line Tools only (no Xcode).
// scripts/build_app.sh assembles the app bundle around it.
let package = Package(
    name: "AIUsage",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "AIUsage",
            path: "AIUsage",
            exclude: ["Assets.xcassets", "AppIcon.icon"]
        ),
        .testTarget(
            name: "AIUsageTests",
            dependencies: ["AIUsage"],
            path: "Tests/AIUsageTests"
        ),
    ]
)
