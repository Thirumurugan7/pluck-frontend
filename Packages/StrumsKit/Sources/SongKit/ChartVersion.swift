import Foundation

/// How a version has been received.
public struct VersionRating: Hashable, Sendable, Codable {
    public var upvotes: Int
    public var downvotes: Int

    public init(upvotes: Int = 0, downvotes: Int = 0) {
        self.upvotes = upvotes
        self.downvotes = downvotes
    }

    public var total: Int { upvotes + downvotes }

    /// Lower bound of the Wilson score interval.
    ///
    /// A plain ratio would rank a version with one upvote above one with
    /// ninety-five out of a hundred, which is how a chart nobody has checked
    /// ends up presented as the best available. This asks instead what the
    /// worst plausible true rating is given the evidence, so confidence has to
    /// be earned by volume.
    public var score: Double {
        guard total > 0 else { return 0 }
        let n = Double(total)
        let positive = Double(upvotes) / n
        // 1.96 -> 95% confidence.
        let z = 1.96
        let numerator = positive + z * z / (2 * n)
            - z * ((positive * (1 - positive) + z * z / (4 * n)) / n).squareRoot()
        return numerator / (1 + z * z / n)
    }
}

/// One arrangement of a song.
///
/// Automatic transcription is not reliable enough to be the last word, so a
/// chart is not a single fact about a song but a set of competing attempts.
/// Players correct them, publish them, and rate each other's, and the one that
/// earns the most confidence becomes the standard.
public struct ChartVersion: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    /// Which song this is an arrangement of. Several versions share this.
    public let songID: String
    public let name: String
    public let song: Song
    /// Nil for versions that shipped with the app.
    public let authorName: String?
    public let createdAt: Date
    /// Local drafts are private until published.
    public var isPublished: Bool
    public var rating: VersionRating

    public init(
        id: String = UUID().uuidString,
        songID: String,
        name: String,
        song: Song,
        authorName: String? = nil,
        createdAt: Date = Date(),
        isPublished: Bool = false,
        rating: VersionRating = VersionRating()
    ) {
        self.id = id
        self.songID = songID
        self.name = name
        self.song = song
        self.authorName = authorName
        self.createdAt = createdAt
        self.isPublished = isPublished
        self.rating = rating
    }

    public var isMine: Bool { authorName == nil ? false : true }
}

/// Where versions live.
///
/// A protocol because the local store and a shared backend differ only in
/// where the bytes go; nothing above this cares which is in use.
public protocol ChartVersionStore: Sendable {
    func versions(forSongID songID: String) async throws -> [ChartVersion]
    func save(_ version: ChartVersion) async throws
    func delete(id: String) async throws
    func rate(id: String, thumbsUp: Bool) async throws
}

extension ChartVersionStore {
    /// The version to open by default: the best-rated published arrangement,
    /// falling back to the earliest if none has been rated.
    public func standardVersion(forSongID songID: String) async throws -> ChartVersion? {
        let all = try await versions(forSongID: songID)
        let published = all.filter(\.isPublished)
        let pool = published.isEmpty ? all : published
        return pool.max {
            $0.rating.score == $1.rating.score
                ? $0.createdAt > $1.createdAt
                : $0.rating.score < $1.rating.score
        }
    }
}

/// Versions kept on this device.
///
/// Backed by a single JSON file rather than a database: a handful of charts per
/// song is not a data problem, and a readable file makes a corrupted store
/// something a person can look at.
public actor LocalChartVersionStore: ChartVersionStore {
    private let url: URL
    private var cache: [ChartVersion]?

    public init(url: URL) {
        self.url = url
    }

    public init(directory: URL = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
    )[0]) {
        self.url = directory.appendingPathComponent("chart-versions.json")
    }

    private func loadAll() throws -> [ChartVersion] {
        if let cache { return cache }
        guard FileManager.default.fileExists(atPath: url.path) else {
            cache = []
            return []
        }
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode([ChartVersion].self, from: data)
        cache = decoded
        return decoded
    }

    private func persist(_ versions: [ChartVersion]) throws {
        cache = versions
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(versions).write(to: url, options: .atomic)
    }

    public func versions(forSongID songID: String) async throws -> [ChartVersion] {
        try loadAll()
            .filter { $0.songID == songID }
            .sorted { $0.createdAt < $1.createdAt }
    }

    public func save(_ version: ChartVersion) async throws {
        var all = try loadAll()
        if let index = all.firstIndex(where: { $0.id == version.id }) {
            all[index] = version
        } else {
            all.append(version)
        }
        try persist(all)
    }

    public func delete(id: String) async throws {
        var all = try loadAll()
        all.removeAll { $0.id == id }
        try persist(all)
    }

    public func rate(id: String, thumbsUp: Bool) async throws {
        var all = try loadAll()
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        if thumbsUp {
            all[index].rating.upvotes += 1
        } else {
            all[index].rating.downvotes += 1
        }
        try persist(all)
    }
}
