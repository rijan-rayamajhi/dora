// swift-tools-version:6.3
import PackageDescription
let package = Package(name: "EdithVoice", platforms: [.macOS("26.0")],
    dependencies: [.package(url: "https://github.com/Blaizzy/mlx-audio-swift.git", revision: "ea001a1087a813abd1d73d7267fb9f807bddb319"), .package(url: "https://github.com/ml-explore/mlx-swift.git", from: "0.33.0")],
    targets: [.executableTarget(name: "EdithVoice", dependencies: [.product(name: "MLXAudioTTS", package: "mlx-audio-swift"), .product(name: "MLXAudioSTT", package: "mlx-audio-swift"), .product(name: "MLXAudioVAD", package: "mlx-audio-swift"), .product(name: "MLX", package: "mlx-swift")], swiftSettings: [.swiftLanguageMode(.v5)])])
