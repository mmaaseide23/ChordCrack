import Foundation

/// One shared daily chord with a six-guess budget, independent of the legacy listening sets.
struct DailyFretboardRiff {
    static let maxGuesses = 6
    static let choices = ChordType.basicChords
    let day: Int
    let answer: ChordType
    private(set) var guesses: [ChordType]

    init(date: Date = Date(), guesses: [ChordType] = []) {
        day = Int(floor(date.timeIntervalSince1970 / 86_400))
        // Stable integer mixing, not Swift's process-randomized hashing.
        var seed = UInt64(bitPattern: Int64(day)) &+ 0x9e3779b97f4a7c15
        seed = (seed ^ (seed >> 30)) &* 0xbf58476d1ce4e5b9
        seed = (seed ^ (seed >> 27)) &* 0x94d049bb133111eb
        seed ^= seed >> 31
        answer = Self.choices[Int(seed % UInt64(Self.choices.count))]
        self.guesses = []
        for guess in guesses { _ = submit(guess) }
    }

    var won: Bool { guesses.last == answer }
    var finished: Bool { won || guesses.count == Self.maxGuesses }
    var attempt: Int { finished ? 7 : guesses.count + 1 }
    var remaining: Int { Self.maxGuesses - guesses.count }
    var storageKey: String { "dailyFretboardRiff.v1.\(day)" }
    var dateLabel: String {
        DailyRiffPuzzle(date: Date(timeIntervalSince1970: Double(day) * 86_400)).dateLabel
    }
    var jumbledPositions: [Int] {
        // Same fret numbers, intentionally not their correct strings.
        answer.fingerPositions.filter { $0.fret > 0 }.map(\.fret).sorted()
    }
    var revealedIndex: Int { abs(day % max(1, jumbledPositions.count)) }
    var summary: String {
        let markers = (0..<Self.maxGuesses).map { index in
            index >= guesses.count ? "⬜️" : guesses[index] == answer ? "🟩" : "🟥"
        }.joined()
        return "ChordCrack Daily Riff \(dateLabel)\n\(won ? String(guesses.count) : "X")/6 \(markers)"
    }

    @discardableResult mutating func submit(_ guess: ChordType) -> Bool {
        guard !finished, Self.choices.contains(guess), !guesses.contains(guess) else { return false }
        guesses.append(guess)
        return true
    }
}
