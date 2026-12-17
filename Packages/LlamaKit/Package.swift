// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LlamaKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "LlamaKit", targets: ["LlamaKit"])
    ],
    targets: [
        // Official llama.cpp prebuilt XCFramework (Metal on iOS).
        // Pinned intentionally: update URL + checksum together when upgrading.
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b11887/llama-b11887-xcframework.zip",
            checksum: "85aa7c9195918470c2de8dadf432bd8d01f5f7de2a4e65c1014491880ce673b6"
        ),
        .target(
            name: "LlamaKit",
            dependencies: ["llama"]
        )
    ]
)
