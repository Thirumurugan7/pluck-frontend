import Foundation
import Observation
import SongKit

/// A song in the collection, and the recording it came from.
struct LibraryEntry: Identifiable, Codable, Hashable {
    let id: String
    var song: Song
    /// File name inside the app's own audio folder, if this song has a
    /// recording. Bundled songs have none and play the synthesised backing.
    var audioFileName: String?
    /// Seconds into the recording where the chart's first beat lands.
    var alignment: TimeInterval
    /// How well the audio matched any chord at all, when it was recognised.
    var confidence: Double?
    var addedAt: Date

    init(
        id: String = UUID().uuidString,
        song: Song,
        audioFileName: String? = nil,
        alignment: TimeInterval = 0,
        confidence: Double? = nil,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.song = song
        self.audioFileName = audioFileName
        self.alignment = alignment
        self.confidence = confidence
        self.addedAt = addedAt
    }
}

/// The collection.
///
/// Imported audio is copied into the app's own storage rather than referenced
/// where the user found it. A picked file lives outside the sandbox and its
/// permission does not survive a relaunch, so a library of references would
/// quietly become a library of broken ones.
@MainActor
@Observable
final class SongLibrary {

    private(set) var entries: [LibraryEntry] = []

    private let storeURL: URL
    private let audioDirectory: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0].appendingPathComponent("Strums", isDirectory: true)

        self.storeURL = base.appendingPathComponent("library.json")
        self.audioDirectory = base.appendingPathComponent("Audio", isDirectory: true)

        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(
            at: audioDirectory,
            withIntermediateDirectories: true
        )
        load()
    }

    // MARK: - Reading

    /// Bundled songs first, then imports newest first — what you just added is
    /// what you most likely want.
    var sorted: [LibraryEntry] {
        entries.sorted { $0.addedAt > $1.addedAt }
    }

    func audioURL(for entry: LibraryEntry) -> URL? {
        guard let name = entry.audioFileName else { return nil }
        let url = audioDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: - Writing

    /// Copies a picked recording into the app's storage and returns its name.
    func storeAudio(from source: URL) throws -> String {
        let name = "\(UUID().uuidString).\(source.pathExtension.isEmpty ? "m4a" : source.pathExtension)"
        let destination = audioDirectory.appendingPathComponent(name)

        // The picker hands back a file outside the sandbox; access has to be
        // claimed for the copy and given back straight after.
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        try FileManager.default.copyItem(at: source, to: destination)
        return name
    }

    func add(_ entry: LibraryEntry) {
        entries.removeAll { $0.id == entry.id }
        entries.append(entry)
        save()
    }

    /// Replaces a chart in place, for saving edits.
    func update(song: Song, for id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].song = song
        save()
    }

    func setAlignment(_ alignment: TimeInterval, for id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].alignment = alignment
        save()
    }

    func remove(id: String) {
        if let entry = entries.first(where: { $0.id == id }), let name = entry.audioFileName {
            try? FileManager.default.removeItem(at: audioDirectory.appendingPathComponent(name))
        }
        entries.removeAll { $0.id == id }
        save()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: storeURL) else {
            seedIfEmpty()
            return
        }
        entries = (try? JSONDecoder().decode([LibraryEntry].self, from: data)) ?? []
        seedIfEmpty()
    }

    /// The bundled chart, so a fresh install has something to open.
    private func seedIfEmpty() {
        guard entries.isEmpty else { return }
        entries = [
            LibraryEntry(
                id: "bundled-kitchen-light",
                song: DemoContent.song,
                addedAt: Date(timeIntervalSince1970: 0)
            )
        ]
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(entries).write(to: storeURL, options: .atomic)
    }
}
