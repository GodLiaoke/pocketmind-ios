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
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b13435/llama-b13435-xcframework.zip",
            checksum: "40214ecb637b019a29fb546d20417989f5a239b3fdfdb4c670238024acffdcd0"
        ),
        .target(
            name: "LlamaKit",
            dependencies: ["llama"]
        )
    ]
)
