// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StrumsKit",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "ChordKit", targets: ["ChordKit"]),
        .library(name: "SongKit", targets: ["SongKit"]),
        .library(name: "AudioEngineKit", targets: ["AudioEngineKit"]),
    ],
    targets: [
        // Chord vocabulary: notes, voicings, fingerings, diagram geometry.
        .target(name: "ChordKit"),
        .testTarget(name: "ChordKitTests", dependencies: ["ChordKit"]),

        // Charts, strumming patterns, and the timeline compiler that every
        // other subsystem reads its timing from.
        .target(name: "SongKit", dependencies: ["ChordKit"]),
        .testTarget(name: "SongKitTests", dependencies: ["SongKit"]),

        // Karplus-Strong string synthesis and offline timeline rendering.
        .target(name: "AudioEngineKit", dependencies: ["SongKit", "ChordKit"]),
        .testTarget(name: "AudioEngineKitTests", dependencies: ["AudioEngineKit"]),

        // Renders a demo chart to a WAV, so tone changes can be judged by ear
        // without building and launching the app.
        .executableTarget(name: "StrumsBounce", dependencies: ["AudioEngineKit", "SongKit", "ChordKit"]),

        // Modules are declared here as they land, so the package always builds:
        //   ListenKit   — pitch detection, onset detection, strum scoring
        //   ProgressKit — sessions, streaks, badges
    ],
    swiftLanguageModes: [.v6]
)
