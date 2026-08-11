import Foundation

public enum StrumDirection: String, Hashable, Sendable, Codable {
    case down, up
    /// Percussive muted strum — the "chuck" that carries most pop rhythms.
    case mute
    /// Nothing played on this subdivision. The hand still moves; only the
    /// contact is skipped, which is why rests are steps rather than gaps.
    case rest
}

public struct StrumStep: Hashable, Sendable, Codable {
    public let direction: StrumDirection
    public let accent: Bool

    public init(direction: StrumDirection, accent: Bool = false) {
        self.direction = direction
        self.accent = accent
    }

    public var isSounded: Bool { direction != .rest }
}

/// A repeating strumming figure, written in the notation guitarists already use.
///
/// One character per subdivision, read left to right:
///
///     D  down       U  up       X  muted chuck      -  rest
///
/// Spaces group characters for readability and are ignored. `subdivision` says
/// how many characters make up one beat, so `"D-DU-UDU"` at 2 is the standard
/// eight-eighth-note pattern spanning four beats.
public struct StrummingPattern: Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let steps: [StrumStep]
    /// Steps per beat. 2 = eighths, 4 = sixteenths.
    public let subdivision: Int

    public init(id: String, name: String, steps: [StrumStep], subdivision: Int = 2) {
        self.id = id
        self.name = name
        self.steps = steps
        self.subdivision = subdivision
    }

    /// How many beats one full cycle of the pattern occupies.
    public var beatsPerCycle: Double {
        Double(steps.count) / Double(subdivision)
    }

    /// Beat offset of a step within the cycle.
    public func beatOffset(ofStep index: Int) -> Double {
        Double(index) / Double(subdivision)
    }

    /// Parses the notation above. Returns `nil` on any unrecognised character,
    /// rather than silently dropping it — a typo in a chart should be visible.
    public init?(id: String, name: String, notation: String, subdivision: Int = 2) {
        guard subdivision > 0 else { return nil }
        var parsed: [StrumStep] = []
        for character in notation {
            switch character {
            case " ", "|", "\t":
                continue // grouping only
            case "D":
                parsed.append(StrumStep(direction: .down, accent: true))
            case "d":
                parsed.append(StrumStep(direction: .down))
            case "U":
                parsed.append(StrumStep(direction: .up, accent: true))
            case "u":
                parsed.append(StrumStep(direction: .up))
            case "X", "x":
                parsed.append(StrumStep(direction: .mute))
            case "-", ".", "_":
                parsed.append(StrumStep(direction: .rest))
            default:
                return nil
            }
        }
        guard !parsed.isEmpty else { return nil }
        self.init(id: id, name: name, steps: parsed, subdivision: subdivision)
    }

    /// Renders back to notation. Round-trips for any pattern built from it.
    public var notation: String {
        steps.map { step in
            switch (step.direction, step.accent) {
            case (.down, true): "D"
            case (.down, false): "d"
            case (.up, true): "U"
            case (.up, false): "u"
            case (.mute, _): "X"
            case (.rest, _): "-"
            }
        }.joined()
    }
}

extension StrummingPattern {
    /// The figures a learner meets first, in teaching order.
    public static let builtIn: [StrummingPattern] = [
        StrummingPattern(
            id: "all-down",
            name: "All Downs",
            notation: "D-D-D-D-"
        )!,
        StrummingPattern(
            id: "down-up",
            name: "Down Up",
            notation: "DUDUDUDU"
        )!,
        StrummingPattern(
            id: "old-faithful",
            name: "Old Faithful",
            notation: "D-DU-UDU"
        )!,
        StrummingPattern(
            id: "folk",
            name: "Folk",
            notation: "D-DUD-DU"
        )!,
        StrummingPattern(
            id: "chuck",
            name: "Chuck",
            notation: "D-X-D-X-"
        )!,
        StrummingPattern(
            id: "sixteen-pop",
            name: "Pop Sixteenths",
            notation: "D-DU-UDU-UDU-UDU",
            subdivision: 4
        )!,
    ]

    public static func builtIn(id: String) -> StrummingPattern? {
        builtIn.first { $0.id == id }
    }
}
