import SwiftUI
import AVFoundation

/// The featured Daily Riff restores the six-guess guitar-neck experience.
struct DailyFretboardRiffView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var game: DailyFretboardRiff
    @State private var listened = false
    @StateObject private var audio = AudioManager { name in
        // Reuse the Daily Riff's existing isolated string samples.
        guard let data = DesignDemo.stringTone(named: name) else { throw URLError(.cannotDecodeContentData) }
        return data
    }
    private let defaults: UserDefaults?

    init() {
        let date = Date()
        let defaults = DesignDemo.isEnabled ? nil : UserDefaults.standard
        self.defaults = defaults
        let initial = DailyFretboardRiff(date: date)
        let guesses = defaults?.stringArray(forKey: initial.storageKey)?.compactMap(ChordType.init(rawValue:)) ?? []
        #if DEBUG
        if DesignDemo.isEnabled && ProcessInfo.processInfo.arguments.contains("--daily-fretboard-hint") {
            let misses = DailyFretboardRiff.choices.filter { $0 != initial.answer }
            _game = State(initialValue: DailyFretboardRiff(date: date, guesses: Array(misses.prefix(4))))
        } else {
            _game = State(initialValue: DailyFretboardRiff(date: date, guesses: guesses))
        }
        #else
        _game = State(initialValue: DailyFretboardRiff(date: date, guesses: guesses))
        #endif
    }

    private var busy: Bool { audio.isLoading || audio.isPlaying }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("\(game.dateLabel) · UTC").font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(ColorTheme.primaryGreen)
                    Text(game.finished ? (game.won ? "You cracked it!" : "That was a tricky one.") : "Can you crack today’s sound?")
                        .font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("fretboard.title")
                    attemptStrip
                    VStack(spacing: 8) {
                        GuitarNeckView(chord: game.answer, currentAttempt: game.attempt,
                                       jumbledPositions: game.jumbledPositions, revealedFingerIndex: game.revealedIndex)
                            .accessibilityLabel(game.finished ? "Guitar fingering for \(game.answer.rawValue)" : "Guitar fretboard · \(hint)")
                            .accessibilityIdentifier("fretboard.neck")
                        Text(hint).font(.caption.weight(.medium)).foregroundStyle(ColorTheme.textSecondary)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("fretboard.hint")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(8)
                    .background(ColorTheme.cardBackground, in: RoundedRectangle(cornerRadius: 20))

                    Button(action: listen) {
                        Label(audio.isPlaying ? "Listening…" : audio.isLoading ? "Preparing…" : game.finished ? "Hear the answer" : "Play mystery chord", systemImage: audio.isPlaying ? "waveform" : "play.fill")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ColorTheme.primaryGreen)
                    .foregroundStyle(ColorTheme.background)
                    .disabled(busy)
                    .accessibilityIdentifier("fretboard.listen")
                    if let error = audio.errorMessage {
                        Text(error).font(.caption).foregroundStyle(ColorTheme.warning)
                    }
                    if !game.finished {
                        if game.attempt >= 3 {
                            Button {
                                audio.resetForNewAttempt()
                                audio.playChord(game.answer, hintType: .audioOptions, audioOption: .individual)
                            } label: {
                                Label("Hear individual strings", systemImage: "music.note.list")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }.disabled(busy).accessibilityIdentifier("fretboard.strings")
                        }
                        Text("Which chord is it?").font(.headline)
                        chordGrid
                    } else {
                        Text("The answer was \(game.answer.rawValue).").font(.headline).accessibilityIdentifier("fretboard.answer")
                        ShareLink(item: game.summary) {
                            Label("Share your result", systemImage: "square.and.arrow.up")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                        }.buttonStyle(.bordered).accessibilityIdentifier("fretboard.share")
                        Text("Come back tomorrow for a new shared chord.").font(.subheadline)
                            .foregroundStyle(ColorTheme.textSecondary)
                    }
                }.padding(20).frame(maxWidth: 620).frame(maxWidth: .infinity)
            }
            .background(ColorTheme.background.ignoresSafeArea())
            .foregroundStyle(ColorTheme.textPrimary)
            .navigationTitle("Daily Riff").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { audio.resetForNewAttempt(); dismiss() }.accessibilityIdentifier("fretboard.close")
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(ColorTheme.primaryGreen)
        .onChange(of: audio.isPlaying) { _, playing in
            if playing { NotificationCenter.default.post(name: .triggerStringShake, object: nil) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { audio.resetForNewAttempt() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            if let value = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
               value == AVAudioSession.InterruptionType.began.rawValue { audio.resetForNewAttempt() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
            if let value = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
               value == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { audio.resetForNewAttempt() }
        }
        .onDisappear { audio.resetForNewAttempt() }
    }

    private var attemptStrip: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(game.finished ? (game.won ? "Solved in \(game.guesses.count) of 6" : "6 of 6 guesses used") : "Guess \(game.attempt) of 6")
                .font(.subheadline.weight(.bold)).accessibilityIdentifier("fretboard.attempt")
            HStack(spacing: 5) {
                ForEach(0..<DailyFretboardRiff.maxGuesses, id: \.self) { i in
                    let guess = i < game.guesses.count ? game.guesses[i] : nil
                    Text(guess?.rawValue ?? String(i + 1))
                        .font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity, minHeight: 35)
                        .foregroundStyle(guess == nil ? ColorTheme.textSecondary : ColorTheme.background)
                        .background(guess == nil ? ColorTheme.cardBackground : guess == game.answer ? ColorTheme.primaryGreen : ColorTheme.warning, in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(!game.finished && i == game.guesses.count ? ColorTheme.primaryGreen : Color.clear, lineWidth: 1.5))
                        .accessibilityLabel(guess.map { "Guess \(i + 1): \($0.rawValue), \($0 == game.answer ? "correct" : "incorrect")" } ?? "Guess \(i + 1): unused")
                }
            }
        }
    }

    private var chordGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 110 : 42), spacing: 7)], spacing: 8) {
            ForEach(DailyFretboardRiff.choices) { chord in
                Button {
                    if game.submit(chord) {
                        defaults?.set(game.guesses.map(\.rawValue), forKey: game.storageKey)
                        audio.resetForNewAttempt()
                        if game.won { HapticManager.shared.correctAnswer() }
                        else { HapticManager.shared.incorrectAnswer() }
                    }
                } label: {
                    Text(chord.rawValue).font(.headline).frame(maxWidth: .infinity, minHeight: 42)
                        .foregroundStyle(game.guesses.contains(chord) ? ColorTheme.textSecondary : ColorTheme.textPrimary)
                        .background(ColorTheme.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(ColorTheme.separator, lineWidth: 1))
                }.buttonStyle(.plain)
                    .disabled(!listened || busy || game.guesses.contains(chord))
                    .accessibilityIdentifier("fretboard.guess.\(chord.rawValue)")
            }
        }
    }

    private var hint: String {
        if game.finished { return "Here’s the full chord shape on the fretboard." }
        switch game.attempt {
        case 5: return "Clue: the fret numbers are right, but the strings are mixed up."
        case 6: return "Clue: the yellow dot is one correct finger position."
        case 3, 4: return "New clue unlocked: listen to each string separately."
        default: return "Listen to the chord. New clues unlock as you guess."
        }
    }

    private func listen() {
        audio.playChordSequence([game.answer]) { listened = true }
    }
}
