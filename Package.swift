// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "voiceink-haas-bridge",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "haas-bridge", targets: ["haas-bridge"])],
    dependencies: [
        // scripts/setup.sh が固定コミットで取得する。
        .package(name: "HaasCoreML", path: ".deps/Haas-ASR/ondevice/coreml/swift")
    ],
    targets: [
        // 通信・辞書・合言葉。モデルに依存しないので、モデルなしでテストできる。
        .target(name: "HaasBridgeCore"),
        .executableTarget(
            name: "haas-bridge",
            dependencies: ["HaasBridgeCore", .product(name: "HaasCoreML", package: "HaasCoreML")]
        ),
        .testTarget(name: "HaasBridgeCoreTests", dependencies: ["HaasBridgeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
