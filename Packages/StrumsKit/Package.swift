// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StrumsKit",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "ChordKit", targets: ["ChordKit"]),
    ],
    targets: [
        // Chord vocabulary: notes, voicings, fingerings, diagram geometry.
        .target(name: "ChordKit"),
        .testTarget(name: "ChordKitTests", dependencies: ["ChordKit"]),

        // Modules are declared here as they land, so the package always builds:
        //   SongKit        — charts and the timeline compiler
        //   AudioEngineKit — Karplus-Strong synthesis, sample-accurate transport
        //   ListenKit      — pitch detection, onset detection, strum scoring
        //   ProgressKit    — sessions, streaks, badges
    ],
    swiftLanguageModes: [.v6]
)
