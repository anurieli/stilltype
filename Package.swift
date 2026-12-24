// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OpenSpeech",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "OpenSpeech", targets: ["Studio"])],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git",
                 revision: "7e73ea3099706a21cf06e478c4440d1e9cdd0830", traits: [])
    ],
    targets: [
        .target(name: "DictationCore"),
        .executableTarget(name: "Studio", dependencies: ["DictationCore", .product(name: "FluidAudio", package: "FluidAudio")]),
        .testTarget(name: "DictationCoreTests", dependencies: ["DictationCore"]),
        .testTarget(name: "StudioTests", dependencies: ["Studio","DictationCore"])
    ], swiftLanguageModes: [.v5]
)
