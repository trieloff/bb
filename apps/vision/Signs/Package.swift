// swift-tools-version: 6.3
import PackageDescription

// Apart from the app, as SF Giant's plug-in reads all code of its target on each build and
// writes some that Scripts/check.mjs doesn't have.
let package = Package(
    name: "Signs",
    platforms: [.iOS(.v26), .macCatalyst(.v26), .visionOS(.v26)],
    products: [.library(name: "Signs", targets: ["Signs"])],
    dependencies: [
        // 1.0.0. Its manifest has the checksums of what it downloads.
        .package(
            url: "https://github.com/edwardsanchez/sf-giant",
            revision: "9085ffe7b100e16416363bd3b8527825b9064bc8")
    ],
    targets: [
        .target(
            name: "Signs",
            dependencies: [.product(name: "SFGiant", package: "sf-giant")],
            path: "Sources",
            swiftSettings: [.enableUpcomingFeature("InternalImportsByDefault")],
            plugins: [.plugin(name: "SFGiantBaker", package: "sf-giant")])
    ])
