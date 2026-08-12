import ChordKit
import Foundation
import Testing
@testable import SongKit

private func chord(_ symbol: String) -> Chord {
    guard let chord = Chord(symbol: symbol) else { fatalError("bad fixture chord") }
    return chord
}

private func fixtureSong(id: String = "song-1") -> Song {
    Song(
        id: id,
        title: "Fixture",
        artist: "Test",
        tempo: 120,
        sections: [
            Section(name: "Verse", kind: .verse, bars: [.whole(chord("C"), beats: 4)])
        ]
    )
}

private func temporaryStore() -> LocalChartVersionStore {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("versions-\(UUID().uuidString).json")
    return LocalChartVersionStore(url: url)
}

@Suite("Version rating")
struct VersionRatingTests {
    @Test("An unrated version scores zero rather than perfect")
    func unrated() {
        #expect(VersionRating().score == 0)
    }

    @Test("Volume beats a lucky single vote")
    func confidenceRequiresEvidence() {
        // The failure a plain ratio produces: one upvote reads as 100% and
        // outranks a version ninety-five people have vouched for. That would
        // put an unchecked chart in front of a proven one.
        let lucky = VersionRating(upvotes: 1, downvotes: 0)
        let proven = VersionRating(upvotes: 95, downvotes: 5)
        #expect(proven.score > lucky.score)
    }

    @Test("More agreement raises the score")
    func monotonic() {
        let modest = VersionRating(upvotes: 10, downvotes: 1)
        let strong = VersionRating(upvotes: 100, downvotes: 10)
        #expect(strong.score > modest.score)
    }

    @Test("Disagreement lowers it")
    func downvotesCount() {
        let good = VersionRating(upvotes: 20, downvotes: 1)
        let contested = VersionRating(upvotes: 20, downvotes: 15)
        #expect(good.score > contested.score)
    }

    @Test("Scores stay within bounds")
    func bounded() {
        for rating in [
            VersionRating(upvotes: 0, downvotes: 50),
            VersionRating(upvotes: 500, downvotes: 0),
            VersionRating(upvotes: 3, downvotes: 3),
        ] {
            #expect(rating.score >= 0 && rating.score <= 1)
        }
    }
}

@Suite("Version store")
struct ChartVersionStoreTests {
    @Test("A saved version comes back")
    func saveAndLoad() async throws {
        let store = temporaryStore()
        let version = ChartVersion(songID: "song-1", name: "My version", song: fixtureSong())
        try await store.save(version)

        let loaded = try await store.versions(forSongID: "song-1")
        #expect(loaded.count == 1)
        #expect(loaded.first?.name == "My version")
        #expect(loaded.first?.song.sections.count == 1, "the chart survives the round trip")
    }

    @Test("Versions are scoped to their song")
    func scoping() async throws {
        let store = temporaryStore()
        try await store.save(ChartVersion(songID: "a", name: "A", song: fixtureSong(id: "a")))
        try await store.save(ChartVersion(songID: "b", name: "B", song: fixtureSong(id: "b")))

        #expect(try await store.versions(forSongID: "a").count == 1)
        #expect(try await store.versions(forSongID: "b").first?.name == "B")
        #expect(try await store.versions(forSongID: "c").isEmpty)
    }

    @Test("Saving the same id updates rather than duplicates")
    func update() async throws {
        let store = temporaryStore()
        var version = ChartVersion(songID: "song-1", name: "Draft", song: fixtureSong())
        try await store.save(version)

        version.isPublished = true
        try await store.save(version)

        let loaded = try await store.versions(forSongID: "song-1")
        #expect(loaded.count == 1)
        #expect(loaded.first?.isPublished == true)
    }

    @Test("Rating accumulates")
    func rating() async throws {
        let store = temporaryStore()
        let version = ChartVersion(songID: "song-1", name: "V", song: fixtureSong())
        try await store.save(version)

        try await store.rate(id: version.id, thumbsUp: true)
        try await store.rate(id: version.id, thumbsUp: true)
        try await store.rate(id: version.id, thumbsUp: false)

        let loaded = try await store.versions(forSongID: "song-1").first
        #expect(loaded?.rating.upvotes == 2)
        #expect(loaded?.rating.downvotes == 1)
    }

    @Test("Deleting removes it")
    func delete() async throws {
        let store = temporaryStore()
        let version = ChartVersion(songID: "song-1", name: "V", song: fixtureSong())
        try await store.save(version)
        try await store.delete(id: version.id)
        #expect(try await store.versions(forSongID: "song-1").isEmpty)
    }

    @Test("The standard version is the best-rated published one")
    func standardIsBestRated() async throws {
        let store = temporaryStore()
        let weak = ChartVersion(
            songID: "song-1", name: "Weak", song: fixtureSong(),
            isPublished: true, rating: VersionRating(upvotes: 2, downvotes: 4)
        )
        let strong = ChartVersion(
            songID: "song-1", name: "Strong", song: fixtureSong(),
            isPublished: true, rating: VersionRating(upvotes: 60, downvotes: 3)
        )
        try await store.save(weak)
        try await store.save(strong)

        #expect(try await store.standardVersion(forSongID: "song-1")?.name == "Strong")
    }

    @Test("An unpublished draft does not become the standard while a published one exists")
    func draftsDoNotWin() async throws {
        let store = temporaryStore()
        try await store.save(
            ChartVersion(
                songID: "song-1", name: "Published", song: fixtureSong(),
                isPublished: true, rating: VersionRating(upvotes: 5)
            )
        )
        try await store.save(
            ChartVersion(songID: "song-1", name: "My draft", song: fixtureSong())
        )
        #expect(try await store.standardVersion(forSongID: "song-1")?.name == "Published")
    }

    @Test("With nothing published, the only draft is still offered")
    func fallsBackToDrafts() async throws {
        let store = temporaryStore()
        try await store.save(
            ChartVersion(songID: "song-1", name: "Only draft", song: fixtureSong())
        )
        #expect(try await store.standardVersion(forSongID: "song-1")?.name == "Only draft")
    }

    @Test("An empty store has no standard version")
    func empty() async throws {
        #expect(try await temporaryStore().standardVersion(forSongID: "nothing") == nil)
    }
}
