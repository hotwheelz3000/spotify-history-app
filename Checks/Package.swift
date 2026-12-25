// swift-tools-version: 6.0
import PackageDescription

// Runs the app's import code (linked from Sources/) on made-up exports. Used by the
// Build IPA workflow on branches: swift run --package-path Checks ImportCheck
let package = Package(
    name: "Checks",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/weichsel/ZIPFoundation", from: "0.9.19")],
    targets: [
        .executableTarget(name: "ImportCheck", dependencies: [.product(name: "ZIPFoundation", package: "ZIPFoundation")]),
    ]
)
