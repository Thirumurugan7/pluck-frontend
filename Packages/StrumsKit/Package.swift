// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StrumsKit",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "ChordKit", targets: ["ChordKit"]),
        .library(name: "SongKit", targets: ["SongKit"]),
    ],
    targets: [
        // Chord vocabulary: notes, voicings, fingerings, diagram geometry.
        .target(name: "ChordKit"),
        .testTarget(name: "ChordKitTests", dependencies: ["ChordKit"]),

        // Charts, strumming patterns, and the timeline compiler that every
        // other subsystem reads its timing from.
        .target(name: "SongKit", dependencies: ["ChordKit"]),
        .testTarget(name: "SongKitTests", dependencies: ["SongKit"]),

        // Modules are declared here as they land, so the package always builds:
        //   AudioEngineKit — Karplus-Strong synthesis, sample-accurate transport
        //   ListenKit      — pitch detection, onset detection, strum scoring
        //   ProgressKit    — sessions, streaks, badges
    ],
    swiftLanguageModes: [.v6]
)
