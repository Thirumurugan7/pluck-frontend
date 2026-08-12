// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StrumsKit",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "ChordKit", targets: ["ChordKit"]),
        .library(name: "SongKit", targets: ["SongKit"]),
        .library(name: "AudioEngineKit", targets: ["AudioEngineKit"]),
        .library(name: "ListenKit", targets: ["ListenKit"]),
        .library(name: "RecognitionKit", targets: ["RecognitionKit"]),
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

        // Pitch detection for the tuner, onset detection and strum scoring.
        // Its tests depend on AudioEngineKit so the detectors can be checked
        // against genuinely synthesised guitar rather than only on tones.
        .target(name: "ListenKit", dependencies: ["SongKit"]),
        .testTarget(name: "ListenKitTests", dependencies: ["ListenKit", "AudioEngineKit"]),

        // Turns a recording into a chart: tempo, chroma, chord decoding.
        // Tests depend on AudioEngineKit so the recogniser can be checked
        // against audio rendered from a chart it is expected to recover.
        .target(name: "RecognitionKit", dependencies: ["SongKit", "ChordKit"]),
        .testTarget(
            name: "RecognitionKitTests",
            dependencies: ["RecognitionKit", "AudioEngineKit"]
        ),

        // Modules are declared here as they land, so the package always builds:
        //   ProgressKit — sessions, streaks, badges
    ],
    swiftLanguageModes: [.v6]
)
