import Foundation
import Testing
@testable import ChordCrack

struct DailyFretboardRiffTests {
    @Test func deterministicAndRestorable() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        var game = DailyFretboardRiff(date: date)
        let other = DailyFretboardRiff(date: date.addingTimeInterval(30))
        #expect(game.answer == other.answer)
        let wrong = DailyFretboardRiff.choices.first { $0 != game.answer }!
        let acceptedWrong = game.submit(wrong)
        #expect(acceptedWrong)
        let repeated = game.submit(wrong)
        #expect(!repeated)
        #expect(game.attempt == 2)
        let resumed = DailyFretboardRiff(date: date, guesses: game.guesses)
        #expect(resumed.guesses == game.guesses)
        #expect(resumed.storageKey == game.storageKey)
        let correct = game.submit(game.answer)
        #expect(correct)
        #expect(game.won && game.finished && game.attempt == 7)
        let afterWin = game.submit(wrong)
        #expect(!afterWin)
    }
    @Test func sixMissesRevealAndStop() {
        var game = DailyFretboardRiff()
        let misses = DailyFretboardRiff.choices.filter { $0 != game.answer }
        for guess in misses.prefix(6) {
            let accepted = game.submit(guess)
            #expect(accepted)
        }
        #expect(game.finished && !game.won && game.remaining == 0)
        #expect(game.attempt == 7)
        let afterLoss = game.submit(game.answer)
        #expect(!afterLoss)
        #expect(game.summary.contains("X/6"))
    }
}
