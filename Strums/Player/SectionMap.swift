import Foundation
import SongKit

/// Where each section sits on the clock.
///
/// The compiled timeline says when sections start but not what is in them, and
/// the song says what is in them but not when they start. The player needs
/// both at once — to name the part being played and to find the strumming
/// pattern in force — so they are matched up here, once, rather than searched
/// on every frame.
struct SectionSpan: Identifiable {
    let id: Int
    let section: Section
    let startTime: TimeInterval
    let endTime: TimeInterval

    func contains(_ time: TimeInterval) -> Bool {
        time >= startTime && time < endTime
    }
}

struct SectionMap {
    let spans: [SectionSpan]

    static func build(song: Song, timeline: Timeline) -> SectionMap {
        var starts: [TimeInterval] = []
        for timed in timeline.events {
            if case .sectionStart = timed.event { starts.append(timed.time) }
        }
        // The compiler emits exactly one start per section, in order, so the
        // two lists line up positionally.
        guard starts.count == song.sections.count else { return SectionMap(spans: []) }

        let spans = song.sections.enumerated().map { index, section in
            SectionSpan(
                id: index,
                section: section,
                startTime: starts[index],
                endTime: index + 1 < starts.count ? starts[index + 1] : timeline.duration
            )
        }
        return SectionMap(spans: spans)
    }

    func span(at time: TimeInterval) -> SectionSpan? {
        spans.last { $0.startTime <= time } ?? spans.first
    }
}
