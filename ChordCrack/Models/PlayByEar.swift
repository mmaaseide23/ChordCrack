import Foundation

/// Small, reviewed vocabulary for the first guitar path. Standard tuning, root-position voicings.
enum EarRoot: String, CaseIterable, Codable {
    case a = "A", c = "C", d = "D", e = "E", g = "G"
    var midi: Int { switch self { case .a: 45; case .c: 48; case .d: 50; case .e: 40; case .g: 43 } }
    var location: String { switch self {
    case .a: "A string · open"; case .c: "A string · fret 3"; case .d: "D string · open"
    case .e: "Low E string · open"; case .g: "Low E string · fret 3"
    } }
}
enum EarQuality: String, CaseIterable, Codable {
    case major = "Major", minor = "Minor", seventh = "Dominant 7"
    var intervals: [Int] { switch self { case .major: [0, 4, 7]; case .minor: [0, 3, 7]; case .seventh: [0, 4, 7, 10] } }
}
struct EarChord: Equatable, Hashable, Codable {
    let root: EarRoot
    let quality: EarQuality
    var name: String { root.rawValue + (quality == .minor ? "m" : quality == .seventh ? "7" : "") }
    /// Low E to high E. nil means muted; zero means open. Includes comparison shapes for both qualities of every lesson root.
    var frets: [Int?]? {
        switch (root, quality) {
        case (.g, .major): [3, 2, 0, 0, 0, 3]
        case (.g, .minor): [3, 5, 5, 3, 3, 3]
        case (.c, .minor): [nil, 3, 5, 5, 4, 3]
        case (.a, .major): [nil, 0, 2, 2, 2, 0]
        case (.d, .major): [nil, nil, 0, 2, 3, 2]
        case (.e, .minor): [0, 2, 2, 0, 0, 0]
        case (.c, .major): [nil, 3, 2, 0, 1, 0]
        case (.a, .minor): [nil, 0, 2, 2, 1, 0]
        case (.d, .minor): [nil, nil, 0, 2, 3, 1]
        case (.e, .major): [0, 2, 2, 1, 0, 0]
        case (.a, .seventh): [nil, 0, 2, 0, 2, 0]
        case (.d, .seventh): [nil, nil, 0, 2, 1, 2]
        case (.e, .seventh): [0, 2, 0, 1, 0, 0]
        default: nil
        }
    }
    var notes: [Int] {
        if let frets { return zip([40, 45, 50, 55, 59, 64], frets).compactMap { open, fret in fret.map { open + $0 } } }
        return quality.intervals.map { root.midi + $0 } // Comparison choices outside the taught shapes.
    }
    static let blues: [Self] = [.init(root: .a, quality: .seventh), .init(root: .d, quality: .seventh), .init(root: .e, quality: .seventh)]
}
struct EarLesson: Identifiable {
    let id: Int
    let title: String
    let subtitle: String
    let chords: [EarChord]
    let guided: Bool
    var roots: [EarRoot] { EarRoot.allCases.filter { root in chords.contains { $0.root == root } } }
    static let all: [Self] = [
        .init(id: 0, title: "Follow the bass", subtitle: "Find four roots, then hear major or minor.", chords: [.init(root: .g, quality: .major), .init(root: .d, quality: .major), .init(root: .e, quality: .minor), .init(root: .c, quality: .major)], guided: true),
        .init(id: 1, title: "Hear the color", subtitle: "Find the roots. Listen for a higher or lower third.", chords: [.init(root: .a, quality: .minor), .init(root: .c, quality: .major), .init(root: .d, quality: .minor), .init(root: .e, quality: .major)], guided: true),
        .init(id: 2, title: "Try it on your own", subtitle: "A new order. Use the whole chord and your guitar.", chords: [.init(root: .e, quality: .minor), .init(root: .g, quality: .major), .init(root: .d, quality: .major), .init(root: .c, quality: .major)], guided: false)
    ]
    /// Small original practice bank in G major / E minor. No song excerpts.
    /// Every pattern uses the taught roots but a different order, so repeating the final lesson is useful.
    static let transferProgressions: [[EarChord]] = [
        all[2].chords,
        [.init(root: .g, quality: .major), .init(root: .e, quality: .minor), .init(root: .c, quality: .major), .init(root: .d, quality: .major)],
        [.init(root: .e, quality: .minor), .init(root: .c, quality: .major), .init(root: .g, quality: .major), .init(root: .d, quality: .major)],
        [.init(root: .c, quality: .major), .init(root: .d, quality: .major), .init(root: .g, quality: .major), .init(root: .e, quality: .minor)],
        [.init(root: .d, quality: .major), .init(root: .e, quality: .minor), .init(root: .c, quality: .major), .init(root: .g, quality: .major)],
        [.init(root: .c, quality: .major), .init(root: .g, quality: .major), .init(root: .d, quality: .major), .init(root: .e, quality: .minor)]
    ]
    static func transfer(at index: Int) -> Self {
        .init(id: 2, title: all[2].title, subtitle: "A new order. Use the whole chord and your guitar.", chords: transferProgressions[index], guided: false)
    }
}
struct EarAttempt: Equatable {
    let expected: EarChord
    let chosen: EarChord
    let usedBassHint: Bool
    var usedReference = false
    var assisted: Bool { usedBassHint || usedReference }
    var rootCorrect: Bool { expected.root == chosen.root }
    var qualityCorrect: Bool { expected.quality == chosen.quality }
    var correct: Bool { rootCorrect && qualityCorrect }
    var feedback: String {
        if correct { return "You found both the root and the quality." }
        if rootCorrect { return "Root right: \(expected.root.rawValue). You chose \(chosen.quality.rawValue.lowercased()); listen for \(expected.quality.rawValue.lowercased()) instead. Compare the third above the root." }
        if qualityCorrect { return "Quality right: \(expected.quality.rawValue.lowercased()). The root is \(expected.root.rawValue), not \(chosen.root.rawValue). Match the lowest note, then rebuild the chord." }
        return "Start with the bass: \(expected.root.rawValue). Then compare \(expected.quality.rawValue.lowercased()) against \(chosen.quality.rawValue.lowercased()). Change one part at a time."
    }
}

/// A fixed, traditional 12-bar form, without the optional quick change. Original synthesized accompaniment.
enum BluesForm {
    static let degrees = [0, 0, 0, 0, 1, 1, 0, 0, 2, 1, 0, 2]
    static let chords = degrees.map { EarChord.blues[$0] }
    static let tempos = [60, 80, 100]
    static let changeBars = (1..<12).filter { degrees[$0] != degrees[$0 - 1] }
    static func cue(for bar: Int) -> String {
        switch bar {
        case 0...3: "Settle into home (I). The move to IV comes at bar 5."
        case 4...5: "IV lifts the harmony. Home returns at bar 7."
        case 6...7: "Back home. Listen for the stronger pull of V at bar 9."
        case 8: "V starts the turnaround. IV comes next."
        case 9: "IV steps back toward home."
        case 10: "Home for one bar. V turns us around next."
        default: "V points back to A7 at the top of the next chorus."
        }
    }
}
