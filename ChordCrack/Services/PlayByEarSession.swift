import Foundation
import Combine

@MainActor final class PlayByEarSession: ObservableObject {
    enum Phase { case listen, build, feedback, recap }
    @Published private(set) var lessonIndex = 0
    @Published private(set) var phase: Phase = .listen
    @Published private(set) var attempts: [EarAttempt] = []
    @Published private(set) var choosingRoot = true
    @Published var selectedRoot: EarRoot?
    @Published var selectedQuality: EarQuality?
    @Published private(set) var busy = false
    @Published private(set) var paused = false
    @Published private(set) var error: String?
    @Published private(set) var bassHintUsed = false
    @Published private(set) var referenceUsed = false
    private let player: EarPlaying
    private var transferIndex = 0
    private var generation = 0

    init(player: EarPlaying? = nil) { self.player = player ?? EarPracticePlayer.make() }
    var lesson: EarLesson { lessonIndex == 2 ? EarLesson.transfer(at: transferIndex) : EarLesson.all[lessonIndex] }
    var index: Int { min(attempts.count, 3) }
    var target: EarChord { lesson.chords[index] }
    var canSubmit: Bool { phase == .build && !busy && !paused && selectedRoot != nil && selectedQuality != nil }
    var independentCount: Int { attempts.filter { $0.correct && !$0.assisted }.count }

    func listen() {
        guard phase == .listen || phase == .build, !paused, !busy else { return }
        play(.progression(lesson.chords)) { [weak self] in self?.phase = .build }
    }
    func listenToChord() {
        guard phase == .build, !busy, !paused else { return }
        play(.chord(target))
    }
    func bassHint() {
        guard lesson.guided, phase == .build, !busy, !paused else { return }
        bassHintUsed = true
        play(.root(target.root))
    }
    func compareRoot(_ root: EarRoot) {
        guard lesson.guided, phase == .build, lesson.roots.contains(root), !busy, !paused else { return }
        referenceUsed = true
        play(.root(root))
    }
    func compareQuality() {
        guard !busy, !paused else { return }
        if phase == .build, lesson.guided, let root = selectedRoot {
            referenceUsed = true; play(.qualityContrast(root))
        } else if phase == .feedback, let attempt = attempts.last {
            play(.qualityContrast(attempt.expected.root))
        }
    }
    func chooseRoot(_ root: EarRoot) {
        guard phase == .build, !busy, !paused, lesson.roots.contains(root) else { return }
        selectedRoot = root; selectedQuality = nil; choosingRoot = false
    }
    func changeRoot() {
        guard phase == .build, !busy, !paused else { return }
        selectedQuality = nil; choosingRoot = true
    }
    func chooseQuality(_ quality: EarQuality) {
        guard phase == .build, !choosingRoot, !busy, !paused, quality != .seventh else { return }
        selectedQuality = quality
    }
    func submit() {
        guard canSubmit, let root = selectedRoot, lesson.roots.contains(root),
              let quality = selectedQuality, quality != .seventh else { return }
        attempts.append(.init(expected: target, chosen: .init(root: root, quality: quality), usedBassHint: bassHintUsed, usedReference: referenceUsed))
        phase = .feedback
    }
    func replay(chosen: Bool) {
        guard (phase == .feedback || phase == .recap), !busy, !paused else { return }
        let chords = phase == .recap ? attempts.map { chosen ? $0.chosen : $0.expected }
            : attempts.suffix(1).map { chosen ? $0.chosen : $0.expected }
        play(.progression(chords))
    }
    func next() {
        guard phase == .feedback, !paused else { return }
        stopAudio()
        selectedRoot = nil; selectedQuality = nil; bassHintUsed = false; referenceUsed = false; choosingRoot = true
        phase = attempts.count == 4 ? .recap : .build
    }
    func nextLesson() {
        guard phase == .recap, !paused else { return }
        stopAudio()
        if lessonIndex == 2 {
            transferIndex = EarLesson.transferProgressions.indices.filter { $0 != transferIndex }.randomElement() ?? 0
        } else { lessonIndex += 1 }
        attempts = []; selectedRoot = nil; selectedQuality = nil; bassHintUsed = false; referenceUsed = false; choosingRoot = true; phase = .listen
    }
    func pause() {
        guard phase != .recap else { stopAudio(); return }
        paused = true
        stopAudio()
        if phase == .build { phase = .listen } // A new full listen is required after an interruption.
    }
    func resume() { paused = false }
    func stopAudio() { generation += 1; player.stop(); busy = false; error = nil }
    private func play(_ phrase: EarPhrase, completed: (() -> Void)? = nil) {
        busy = true; error = nil
        let token = generation
        player.play(phrase, time: { _ in }) { [weak self] success in
            guard let self, token == self.generation, !self.paused else { return }
            self.busy = false
            if success { completed?() }
            else { self.error = "Couldn’t play the full sound. Try again; your answers are unchanged." }
        }
    }
}

struct JamChangeAttempt: Equatable {
    let chosen: EarChord
    let previous: EarChord?
    let beat: Int
    let withinWindow: Bool
}

@MainActor final class JamPracticeSession: ObservableObject {
    enum Phase { case ready, preparing, counting, playing, paused, recap }
    @Published private(set) var phase: Phase = .ready
    @Published private(set) var tempo = 60
    @Published private(set) var guided = true
    @Published private(set) var bar = 0
    @Published private(set) var beat = 0
    @Published private(set) var heldChord: EarChord?
    @Published private(set) var answers: [Int: EarChord] = [:]
    @Published private(set) var changes: [Int: JamChangeAttempt] = [:]
    @Published private(set) var assisted: Set<Int> = []
    @Published private(set) var error: String?
    @Published private(set) var recovering = false
    private var closedWindows: Set<Int> = []
    private var entryChords: [Int: EarChord] = [:]
    private var enteredBars: Set<Int> = []
    private let player: EarPlaying
    private var generation = 0
    private var startBar = 0
    private var latestPlaybackTime = 0.0
    init(player: EarPlaying? = nil) { self.player = player ?? EarPracticePlayer.make() }
    var current: EarChord { BluesForm.chords[bar] }
    var correctCount: Int { answers.filter { BluesForm.chords[$0.key] == $0.value }.count }
    var caughtChanges: [Int] {
        BluesForm.changeBars.filter { index in
            guard let change = changes[index] else { return false }
            return change.chosen == BluesForm.chords[index] && change.previous != nil
                && change.previous != change.chosen && change.withinWindow
        }
    }
    var independentCount: Int { caughtChanges.filter { !assisted.contains($0) }.count }
    func changeFeedback(_ index: Int) -> String {
        guard let change = changes[index] else {
            if entryChords[index] == BluesForm.chords[index] { return "Already holding \(BluesForm.chords[index].name) · no switch at this change" }
            return "No switch recorded · listen for \(BluesForm.chords[index].name)"
        }
        if change.chosen != BluesForm.chords[index] { return "First switch: \(change.chosen.name) on beat \(change.beat + 1) · listen for \(BluesForm.chords[index].name)" }
        if change.previous == nil { return "Joined on this chord · establish a chord first" }
        if !change.withinWindow {
            return change.beat >= 2 ? "Right chord on beat \(change.beat + 1) · aim for beat 1 or 2" : "Right chord · this change was replayed after a pause"
        }
        return assisted.contains(index) ? "Caught with support" : "Caught by ear"
    }
    func configure(tempo: Int? = nil, guided: Bool? = nil) {
        guard phase == .ready else { return }
        if let tempo, BluesForm.tempos.contains(tempo) { self.tempo = tempo }
        if let guided { self.guided = guided }
    }
    func start() {
        guard phase == .ready || phase == .paused else { return }
        player.stop(); generation += 1
        let token = generation
        startBar = bar; latestPlaybackTime = 0; phase = .preparing; beat = 0; error = nil; recovering = false
        player.play(.blues(tempo: tempo, startingBar: startBar), time: { [weak self] time in
            guard let self, token == self.generation else { return }
            self.update(time: time)
        }, completion: { [weak self] success in
            guard let self, token == self.generation else { return }
            if success { self.phase = .recap }
            else {
                if self.phase == .playing { self.closedWindows.insert(self.bar) }
                self.phase = .paused; self.error = "Playback stopped. Resume from this bar with a new count-in."
            }
        })
    }
    private func update(time: Double) {
        guard phase == .preparing || phase == .counting || phase == .playing, time.isFinite, time >= latestPlaybackTime else { return }
        if phase == .preparing { phase = .counting }
        latestPlaybackTime = time
        let totalPulses = 4 + (12 - startBar) * 4
        let pulse = min(totalPulses - 1, Int(floor(min(time / (60 / Double(tempo)), Double(totalPulses)))))
        beat = pulse % 4
        guard pulse >= 4 else { return }
        let nextBar = min(11, startBar + (pulse - 4) / 4)
        if nextBar != bar {
            recovering = false
            for completed in bar..<nextBar { closedWindows.insert(completed) }
        }
        // A held choice follows every intervening bar, even if a UI clock tick arrives late.
        for index in bar...nextBar {
            if !enteredBars.contains(index) {
                entryChords[index] = heldChord; enteredBars.insert(index)
            }
            if let heldChord { answers[index] = heldChord }
            if guided { assisted.insert(index) }
        }
        bar = nextBar; phase = .playing
        if beat >= 2 { closedWindows.insert(bar) }
    }
    func answer(_ chord: EarChord) {
        guard phase == .playing, EarChord.blues.contains(chord), heldChord != chord else { return }
        if BluesForm.changeBars.contains(bar), changes[bar] == nil {
            changes[bar] = .init(chosen: chord, previous: heldChord, beat: beat, withinWindow: beat < 2 && !closedWindows.contains(bar))
        }
        heldChord = chord
        answers[bar] = chord
    }
    func recover() {
        guard phase == .playing else { return }
        recovering = true
        assisted.insert(bar)
        // The recovery cue also reveals the next chord, so it must count as assisted too.
        if bar < 11 { assisted.insert(bar + 1) }
    }
    func pause() {
        guard phase == .preparing || phase == .counting || phase == .playing else { return }
        if phase == .playing { closedWindows.insert(bar) }
        generation += 1; player.stop(); phase = .paused
    }
    func reset() {
        generation += 1; player.stop(); phase = .ready
        bar = 0; beat = 0; heldChord = nil; answers = [:]; changes = [:]; closedWindows = []; entryChords = [:]; enteredBars = []
        assisted = []; recovering = false; error = nil
    }
    func stop() { generation += 1; player.stop() }
}
