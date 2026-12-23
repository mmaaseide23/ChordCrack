import Foundation

@MainActor final class EarPracticePlayer: EarPlaying {
    static func make() -> EarPlaying { EarPracticePlayer() }
    var time: ((Double) -> Void)?
    var done: ((Bool) -> Void)?
    var phrase: EarPhrase?
    var stops = 0
    func play(_ phrase: EarPhrase, time: @escaping (Double) -> Void, completion: @escaping (Bool) -> Void) {
        self.phrase = phrase; self.time = time; done = completion
    }
    func stop() { stops += 1; time = nil; done = nil }
    func finish(_ success: Bool = true) { let callback = done; done = nil; callback?(success) }
}
func check(_ value: @autoclosure () -> Bool, _ message: String) {
    guard value() else { fatalError(message) }
}
@main struct Checks {
    @MainActor static func main() {
        var tests = 0
        func test(_ name: String, _ run: () -> Void) { run(); tests += 1; print("PASS \(name)") }
        test("All taught shapes have the right bass and only chord tones") {
            for chord in EarRoot.allCases.flatMap({ root in [EarQuality.major, .minor].map { EarChord(root: root, quality: $0) } }) + EarChord.blues {
                check(chord.frets?.count == 6, "missing six-string fingering")
                check(chord.notes.min() == chord.root.midi, "wrong bass")
                let expected = Set(chord.quality.intervals.map { ($0 + chord.root.midi) % 12 })
                check(Set(chord.notes.map { $0 % 12 }) == expected, "wrong chord tones for \(chord.name)")
            }
        }
        test("Root and quality feedback distinguishes all four outcomes") {
            let target = EarChord(root: .e, quality: .minor)
            for (root, quality) in [(EarRoot.e, EarQuality.minor), (.e, .major), (.g, .minor), (.g, .major)] {
                let attempt = EarAttempt(expected: target, chosen: .init(root: root, quality: quality), usedBassHint: false)
                check(attempt.rootCorrect == (root == .e), "root feedback")
                check(attempt.qualityCorrect == (quality == .minor), "quality feedback")
                check(!attempt.feedback.isEmpty, "missing coaching")
            }
        }
        test("Complete listen gates answers; errors and stale callbacks cannot unlock") {
            let audio = EarPracticePlayer(); let s = PlayByEarSession(player: audio)
            s.selectedRoot = .g; s.selectedQuality = .major; s.submit()
            check(s.attempts.isEmpty, "answered before listen")
            s.listen(); let late = audio.done; s.pause(); s.resume(); late?(true)
            check(s.phase == .listen && !s.canSubmit, "stale listen unlocked")
            s.listen(); audio.finish(false)
            check(s.error != nil && !s.canSubmit, "failure unlocked")
            s.listen(); audio.finish(); check(s.canSubmit, "listen did not unlock")
        }
        test("Root and quality steps preserve choices, clear stale quality and reject input during playback") {
            let audio = EarPracticePlayer(); let s = PlayByEarSession(player: audio)
            s.chooseRoot(.g); check(s.selectedRoot == nil, "root selected before full listen")
            s.listen(); audio.finish(); s.chooseRoot(.g)
            check(!s.choosingRoot && s.selectedRoot == .g && !s.canSubmit, "root did not advance to quality")
            s.chooseQuality(.major); check(s.canSubmit, "quality not selected")
            s.changeRoot(); check(s.choosingRoot && s.selectedQuality == nil && !s.canSubmit, "stale quality kept")
            s.compareRoot(.d); s.chooseRoot(.d); check(s.selectedRoot == .g, "input accepted during sound")
            audio.finish(); s.chooseRoot(.d); s.chooseQuality(.major); s.submit()
            check(s.attempts.count == 1 && !s.attempts[0].rootCorrect && s.attempts[0].qualityCorrect, "wrong feedback")
            s.next(); check(s.choosingRoot && s.selectedRoot == nil && s.selectedQuality == nil, "next chord not reset")
        }
        test("Four first guesses produce exact sequence and stable recap") {
            let audio = EarPracticePlayer(); let s = PlayByEarSession(player: audio)
            s.listen(); audio.finish()
            for chord in s.lesson.chords {
                s.selectedRoot = chord.root; s.selectedQuality = chord.quality
                s.submit(); s.submit(); check(s.phase == .feedback, "missing feedback")
                s.replay(chosen: true); audio.finish(); s.next()
            }
            check(s.phase == .recap && s.attempts.count == 4 && s.independentCount == 4, "wrong recap")
            s.replay(chosen: false); check(audio.phrase?.events.count == 4, "sequence missing")
            s.nextLesson(); check(s.lessonIndex == 1 && s.attempts.isEmpty, "next lesson not reset")
        }
        test("Reference tones never unlock a lesson; bass help is tracked") {
            let audio = EarPracticePlayer(); let s = PlayByEarSession(player: audio)
            s.compareRoot(.g); check(audio.phrase == nil, "reference before listen")
            s.listen(); audio.finish(); s.bassHint(); audio.finish()
            s.selectedRoot = .g; s.selectedQuality = .major; s.submit()
            check(s.attempts[0].usedBassHint && s.independentCount == 0, "hint counted independent")
        }
        test("Transfer lesson removes isolated bass; progress survives pause") {
            let audio = EarPracticePlayer(); let s = PlayByEarSession(player: audio)
            for _ in 0..<2 {
                s.listen(); audio.finish()
                for chord in s.lesson.chords { s.selectedRoot = chord.root; s.selectedQuality = chord.quality; s.submit(); s.next() }
                s.nextLesson()
            }
            s.listen(); audio.finish(); audio.phrase = nil; s.bassHint(); s.compareRoot(.e)
            check(!s.lesson.guided && audio.phrase == nil && !s.bassHintUsed, "transfer leaked hint")
            s.selectedRoot = .e; s.selectedQuality = .minor; s.submit(); s.pause(); s.resume()
            check(s.phase == .feedback && s.attempts.count == 1, "pause lost first answer")
        }
        test("References are recorded as support; quality comparison changes only the third") {
            let audio = EarPracticePlayer(); let s = PlayByEarSession(player: audio)
            s.listen(); audio.finish(); s.compareRoot(.g); audio.finish(); s.chooseRoot(.g); s.compareQuality(); audio.finish()
            s.chooseQuality(.major); s.submit()
            check(s.attempts[0].usedReference && s.independentCount == 0, "reference counted independent")
            let phrase = EarPhrase.qualityContrast(.a)
            check(phrase.events[0].notes == [57,61,64] && phrase.events[1].notes == [57,60,64], "contrast changes more than third")
            s.next(); check(!s.referenceUsed, "support leaked to next chord")
        }
        test("Replaying whole progression preserves the current step and choices") {
            let audio = EarPracticePlayer(); let s = PlayByEarSession(player: audio)
            s.listen(); audio.finish(); s.chooseRoot(.g); s.chooseQuality(.major); s.listen()
            check(s.phase == .build && !s.choosingRoot && !s.canSubmit, "replay moved the UI or allowed input")
            audio.finish(); check(s.canSubmit && s.selectedRoot == .g, "replay lost selection")
        }
        test("Fresh transfer practice changes the pattern without restoring hints") {
            let audio = EarPracticePlayer(); let s = PlayByEarSession(player: audio)
            for _ in 0..<3 {
                s.listen(); audio.finish()
                for chord in s.lesson.chords { s.chooseRoot(chord.root); s.chooseQuality(chord.quality); s.submit(); s.next() }
                if s.lessonIndex < 2 { s.nextLesson() }
            }
            let previous = s.lesson.chords
            s.nextLesson()
            check(s.lessonIndex == 2 && !s.lesson.guided && s.phase == .listen && s.attempts.isEmpty, "fresh practice restored guided state")
            check(s.lesson.chords != previous && EarLesson.transferProgressions.contains(s.lesson.chords), "repeated or unreviewed pattern")
            check(Set(EarLesson.transferProgressions).count == 6, "practice bank has duplicates")
        }
        test("Blues form, duration and pulse are exact at all tempos") {
            check(BluesForm.degrees == [0,0,0,0,1,1,0,0,2,1,0,2], "form changed")
            for tempo in BluesForm.tempos {
                let p = EarPhrase.blues(tempo: tempo)
                check(abs(p.duration - 52 * 60 / Double(tempo)) < 0.001, "duration")
                check(p.events.allSatisfy { $0.time + $0.length <= p.duration }, "sound overruns form")
                check(EarPhrase.blues(tempo: tempo, startingBar: 11).duration == 8 * 60 / Double(tempo), "resume duration")
            }
        }
        test("Audio clock drives count-in and bar boundaries") {
            let audio = EarPracticePlayer(); let s = JamPracticeSession(player: audio)
            s.configure(tempo: 60, guided: false); s.start(); s.answer(.blues[0])
            check(s.answers.isEmpty, "answered during count-in")
            audio.time?(3.99); check(s.phase == .counting, "early bar")
            audio.time?(4); check(s.phase == .playing && s.bar == 0 && s.beat == 0, "first beat")
            audio.time?(20); check(s.bar == 4 && s.current == .blues[1], "IV transition")
            audio.time?(36); check(s.bar == 8 && s.current == .blues[2], "V transition")
            audio.time?(8); audio.time?(-1); audio.time?(.nan)
            check(s.bar == 8 && s.beat == 0, "invalid or backwards clock moved the session")
        }
        test("Preparation has no beat or answers; cancelling it ignores late playback") {
            let audio = EarPracticePlayer(); let s = JamPracticeSession(player: audio)
            s.start(); check(s.phase == .preparing, "count-in shown before audio starts")
            s.answer(.blues[0]); check(s.heldChord == nil, "accepted an answer during render")
            let lateTime = audio.time, lateDone = audio.done
            s.pause(); lateTime?(4); lateDone?(true)
            check(s.phase == .paused && s.answers.isEmpty, "cancelled render resumed")
            s.start(); audio.time?(0); check(s.phase == .counting, "real clock did not start count-in")
        }
        test("Held choice follows the form; constant A7 cannot score changes") {
            let audio = EarPracticePlayer(); let s = JamPracticeSession(player: audio)
            s.configure(tempo: 60, guided: false); s.start(); audio.time?(4); s.answer(.blues[0])
            for bar in 0..<12 { audio.time?(Double(4 + bar * 4)); s.answer(.blues[0]) }
            audio.finish()
            check(BluesForm.changeBars == [4,6,8,9,10,11], "incorrect change count")
            check(s.correctCount == 7 && s.caughtChanges.isEmpty, "constant answer credited as following changes")
            check(s.answers.count == 12 && s.phase == .recap, "held choice did not carry")
            check(s.changeFeedback(6).contains("Already holding A7"), "held-at-boundary explanation missing")
        }
        test("Guided mode is assisted; six timely switches score exactly six changes") {
            let audio = EarPracticePlayer(); let s = JamPracticeSession(player: audio)
            s.configure(tempo: 60); s.start()
            for bar in 0..<12 { audio.time?(Double(4 + bar * 4)); s.answer(BluesForm.chords[bar]) }
            audio.finish()
            check(s.correctCount == 12 && s.caughtChanges.count == 6 && s.independentCount == 0, "guided score")
        }
        test("First switch sticks for scoring; correction changes held chord; recovery marks revealed bars") {
            let audio = EarPracticePlayer(); let s = JamPracticeSession(player: audio)
            s.configure(tempo: 60, guided: false); s.start(); audio.time?(4); s.answer(.blues[0])
            audio.time?(20); s.answer(.blues[2]); s.answer(.blues[1]); s.recover()
            check(s.heldChord == .blues[1] && s.changes[4]?.chosen == .blues[2] && s.caughtChanges.isEmpty, "correction rewrote first switch")
            check(s.assisted == [4,5], "recovery did not track reveal")
            audio.time?(28); s.answer(.blues[0])
            check(!s.recovering && s.caughtChanges == [6] && s.independentCount == 1, "unassisted change not credited")
        }
        test("Two-beat window rejects late and restarted switches; joining cannot count as a change") {
            for time in [21.99, 22.0] {
                let audio = EarPracticePlayer(); let s = JamPracticeSession(player: audio)
                s.configure(tempo: 60, guided: false); s.start(); audio.time?(4); s.answer(.blues[0])
                audio.time?(time); s.answer(.blues[1])
                check(s.caughtChanges.count == (time < 22 ? 1 : 0), "two-beat boundary")
            }
            let audio = EarPracticePlayer(); let s = JamPracticeSession(player: audio)
            s.configure(tempo: 60, guided: false); s.start(); audio.time?(20); s.answer(.blues[1])
            check(s.caughtChanges.isEmpty, "joining counted as change")
            s.reset(); s.start(); audio.time?(4); s.answer(.blues[0]); audio.time?(22); s.pause(); s.start(); audio.time?(4); s.answer(.blues[1])
            check(s.caughtChanges.isEmpty && s.changes[4]?.withinWindow == false, "pause reopened window")
        }
        test("Recovery cannot inflate independent change score, and playback failure keeps progress") {
            let audio = EarPracticePlayer(); let s = JamPracticeSession(player: audio)
            s.configure(tempo: 60, guided: false); s.start(); audio.time?(4); s.answer(.blues[0])
            audio.time?(20); s.answer(.blues[1]); s.recover()
            check(s.caughtChanges.count == 1 && s.independentCount == 0, "cue use claimed independent")
            audio.finish(false)
            check(s.phase == .paused && s.changes.count == 1 && s.error != nil, "failure discarded progress or completed")
        }
        test("Pause/resume starts same bar with count-in and ignores late callbacks") {
            let audio = EarPracticePlayer(); let s = JamPracticeSession(player: audio)
            s.configure(tempo: 60, guided: false); s.start(); audio.time?(24); s.answer(.blues[1])
            let lateTime = audio.time, lateDone = audio.done; s.pause(); lateTime?(48); lateDone?(true)
            check(s.phase == .paused && s.bar == 5, "late callback changed pause")
            s.start(); audio.time?(0); check(s.phase == .counting, "missing resumed count-in")
            audio.time?(4); check(s.bar == 5 && s.answers[5] == .blues[1], "resume changed answer")
            s.configure(tempo: 100, guided: true); check(s.tempo == 60 && !s.guided, "live config changed")
            audio.finish(false); check(s.phase == .paused && s.error != nil, "failure scored completion")
            s.reset(); lateDone?(true); check(s.phase == .ready && s.answers.isEmpty, "reset stale state")
        }
        test("PCM WAV is deterministic, nonempty and bounded; full jam renders") {
            let phrase = EarPhrase.chord(.blues[0])
            let wav = EarPracticeSound.render(phrase)
            check(wav == EarPracticeSound.render(phrase), "nondeterministic")
            check(wav.prefix(4) == Data("RIFF".utf8), "not wave")
            check(wav.count == 44 + Int(ceil(phrase.duration * 22050)) * 2, "wrong duration")
            var peak: Int = 0
            for i in stride(from: 44, to: wav.count, by: 2) { peak = max(peak, abs(Int(Int16(bitPattern: UInt16(wav[i]) | UInt16(wav[i+1]) << 8)))) }
            check(peak > 100 && peak < 32120, "silent or clipped")
            check(EarPracticeSound.render(.blues(tempo: 100)).count > 1_000_000, "missing backing")
        }
        print("\(tests) checks passed; no audio device, network or account used.")
    }
}
