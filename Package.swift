// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MusicFix",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "MusicFixCore", targets: ["MusicFixCore"]),
        .executable(name: "musicfix", targets: ["musicfix"]),
        .executable(name: "MusicFixApp", targets: ["MusicFixApp"]),
    ],
    targets: [
        .target(
            name: "MusicFixCore"
        ),
        .executableTarget(
            name: "musicfix",
            dependencies: ["MusicFixCore"]
        ),
        .executableTarget(
            name: "MusicFixApp",
            dependencies: ["MusicFixCore"]
        ),
        .testTarget(
            name: "MusicFixCoreTests",
            dependencies: ["MusicFixCore"]
        ),
    ]
)
