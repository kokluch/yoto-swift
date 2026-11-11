// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "yoto-swift",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        /// Yoto's REST API: OAuth (PKCE), MYO playlists (lossless card model), uploads, icons,
        /// family library and groups, players.
        .library(name: "YotoAPI", targets: ["YotoAPI"]),
        /// Real-time player control and state over Yoto's MQTT broker.
        .library(name: "YotoRealtime", targets: ["YotoRealtime"]),
        /// `yoto`: the same features from the terminal (macOS).
        .executable(name: "yoto", targets: ["YotoCLI"]),
    ],
    targets: [
        .target(name: "YotoAPI"),
        .target(name: "YotoRealtime"),
        .executableTarget(name: "YotoCLI", dependencies: ["YotoAPI", "YotoRealtime"]),
        .testTarget(name: "YotoAPITests", dependencies: ["YotoAPI"]),
        .testTarget(name: "YotoRealtimeTests", dependencies: ["YotoRealtime"]),
        .testTarget(name: "YotoCLITests", dependencies: ["YotoCLI", "YotoRealtime"]),
    ]
)
