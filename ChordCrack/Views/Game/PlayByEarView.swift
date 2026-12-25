import SwiftUI
import AVFoundation

struct PlayByEarHubView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("From hearing\nto playing.").font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true)
                    Text("Build the habit of finding chords yourself. Then keep your place when the music moves.")
                        .font(.title3).foregroundStyle(ColorTheme.textSecondary)
                    NavigationLink { PlayByEarView() } label: {
                        EarModeCard(number: "01", title: "Get off tabs", subtitle: "Hear → find the root → hear the quality → play", detail: "3 short lessons · Open chords", symbol: "ear", color: ColorTheme.primaryGreen)
                    }.accessibilityIdentifier("ear.open-path")
                    NavigationLink { JamPracticeView() } label: {
                        EarModeCard(number: "02", title: "Stay in the jam", subtitle: "Follow changes and learn to find your way back.", detail: "12-bar blues in A · 60–100 BPM", symbol: "guitars", color: ColorTheme.blues)
                    }.accessibilityIdentifier("ear.open-jam")
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Bring your guitar if you have it", systemImage: "guitars.fill").font(.headline)
                        Text("Standard tuning. Original synthesized practice audio. Tap what you hear, then try the shapes on your guitar. This version checks your listening choices; it does not record or grade your playing.")
                            .foregroundStyle(ColorTheme.textSecondary)
                    }.earCard()
                }.padding(24).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .background(ColorTheme.background).navigationTitle("Play by ear").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() }.accessibilityIdentifier("ear.close") } }
        }.tint(ColorTheme.primaryGreen).preferredColorScheme(.dark)
    }
}
private struct EarModeCard: View {
    let number: String, title: String, subtitle: String, detail: String, symbol: String
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text(number).font(.caption.monospaced().bold()); Spacer(); Image(systemName: symbol).font(.title2) }.foregroundStyle(color)
            Text(title).font(.title.bold()).foregroundStyle(ColorTheme.textPrimary)
            Text(subtitle).font(.body).foregroundStyle(ColorTheme.textSecondary)
            Label(detail, systemImage: "arrow.right").font(.subheadline.weight(.semibold)).foregroundStyle(color)
        }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).earCard()
    }
}

struct PlayByEarView: View {
    @StateObject private var session = PlayByEarSession()
    private enum Focus { case root, quality, feedback, recap }
    @AccessibilityFocusState private var focusedSection: Focus?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("LESSON \(session.lessonIndex + 1) OF 3 · \(session.lesson.guided ? "GUIDED" : "ON YOUR OWN")")
                    .font(.caption.weight(.bold)).foregroundStyle(ColorTheme.primaryGreen)
                Text(session.lesson.title).font(session.phase == .listen ? .largeTitle.bold() : .title2.bold())
                Text(session.lesson.subtitle).foregroundStyle(ColorTheme.textSecondary)
                if session.paused {
                    Text("Paused. Your answers are kept.").font(.headline)
                    EarAction("Resume lesson", id: "ear.resume") { session.resume() }
                } else {
                    if session.phase == .recap { recap }
                    else if session.phase == .feedback { feedback }
                    else { build }
                }
                if let error = session.error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(ColorTheme.warning).accessibilityIdentifier("ear.error") }
            }.padding(24).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(ColorTheme.background).foregroundStyle(ColorTheme.textPrimary)
        .navigationTitle("Get off tabs").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Pause") { session.pause() }.disabled(session.paused || session.phase == .recap).accessibilityIdentifier("ear.pause") } }
        .onChange(of: session.choosingRoot) { _, root in
            if session.phase == .build && !session.paused { focusedSection = root ? .root : .quality }
        }
        .onChange(of: session.phase) { _, phase in
            if phase == .build { focusedSection = session.choosingRoot ? .root : .quality }
            else if phase == .feedback { focusedSection = .feedback }
            else if phase == .recap { focusedSection = .recap }
        }
        .onChange(of: scenePhase) { _, value in if value != .active { session.pause() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            if (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue { session.pause() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
            if (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { session.pause() }
        }
        .onDisappear { session.stopAudio() }
    }
    private var build: some View {
        VStack(alignment: .leading, spacing: 18) {
            sequence
            if session.phase == .listen {
                EarAction(session.busy ? "Preparing your listen…" : "Hear the whole progression", id: "ear.listen", enabled: !session.busy) { session.listen() }
                Text("Four chords, one at a time. Listen through once, then find their roots and qualities.").foregroundStyle(ColorTheme.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text("CHORD \(session.index + 1) OF 4 · \(session.choosingRoot ? "ROOT" : "QUALITY")")
                        .font(.caption.bold()).foregroundStyle(ColorTheme.primaryGreen)
                    EarAction(session.busy ? "Playing…" : "Hear this chord", id: "ear.chord", enabled: !session.busy, secondary: true) { session.listenToChord() }
                    if session.choosingRoot { rootChoices } else { qualityChoices }
                }.earCard()
                Button("Hear the whole progression again") { session.listen() }
                    .font(.subheadline).frame(minHeight: 44).disabled(session.busy).accessibilityIdentifier("ear.listen")
            }
        }
    }
    private var rootChoices: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Find the root").font(.title2.bold()).accessibilityAddTraits(.isHeader).accessibilityFocused($focusedSection, equals: .root)
            Text("Hum the lowest note, then find it on your guitar. Choose the root you hear.")
                .font(.subheadline).foregroundStyle(ColorTheme.textSecondary)
            ForEach(session.lesson.roots, id: \.self) { root in
                HStack(spacing: 8) {
                    Button { session.chooseRoot(root) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(root.rawValue).font(.headline)
                            Text(root.location).font(.caption).foregroundStyle(ColorTheme.textSecondary)
                        }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).padding(.horizontal, 14).contentShape(Rectangle())
                    }.buttonStyle(StudioPressStyle()).accessibilityIdentifier("ear.root.\(root.rawValue)")
                        .accessibilityLabel("Choose root \(root.rawValue), \(root.location)")
                    if session.lesson.guided { Button { session.compareRoot(root) } label: {
                        Image(systemName: "speaker.wave.2.fill").font(.system(size: 20)).frame(width: 48, height: 48)
                    }.accessibilityLabel("Hear reference \(root.rawValue)").accessibilityIdentifier("ear.reference.\(root.rawValue)") }
                }.background(ColorTheme.background, in: RoundedRectangle(cornerRadius: 12)).disabled(session.busy)
            }
            if session.lesson.guided {
                EarAction("Hint: isolate the bass", id: "ear.bass", enabled: !session.busy, secondary: true) { session.bassHint() }
                if session.bassHintUsed || session.referenceUsed { Text("Practice support used for this chord").font(.caption).foregroundStyle(ColorTheme.warning) }
            }
        }
    }
    private var qualityChoices: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Hear the quality").font(.title2.bold()).accessibilityAddTraits(.isHeader).accessibilityFocused($focusedSection, equals: .quality)
            rootSummary
            Text("Major has a higher third; minor has a lower third. Which color do you hear?")
                .font(.subheadline).foregroundStyle(ColorTheme.textSecondary)
            ForEach([EarQuality.major, .minor], id: \.self) { quality in
                Button { session.chooseQuality(quality) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: session.selectedQuality == quality ? "checkmark.circle.fill" : "circle").font(.system(size: 22))
                        Text(quality.rawValue).font(.headline)
                    }.frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, 14)
                        .background(session.selectedQuality == quality ? ColorTheme.primaryGreen.opacity(0.18) : ColorTheme.background, in: RoundedRectangle(cornerRadius: 12))
                }.disabled(session.busy).accessibilityIdentifier("ear.quality.\(quality.rawValue)")
                    .accessibilityAddTraits(session.selectedQuality == quality ? .isSelected : [])
            }
            if session.lesson.guided {
                EarAction("Compare major, then minor", id: "ear.compare-quality", enabled: !session.busy, secondary: true) { session.compareQuality() }
                Text("Same root, only the third changes. Using this comparison marks the choice as supported.").font(.caption).foregroundStyle(ColorTheme.textSecondary)
            }
            EarAction(session.selectedQuality == nil ? "Choose major or minor" : "Check \(session.selectedRoot?.rawValue ?? "")\(session.selectedQuality == .minor ? "m" : "")", id: "ear.check", enabled: session.canSubmit) { session.submit() }
        }
    }
    private var rootSummary: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text("Your root: \(session.selectedRoot?.rawValue ?? "")").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            Button("Change root") { session.changeRoot() }.frame(minHeight: 44).disabled(session.busy).accessibilityIdentifier("ear.change-root")
        }
    }
    private var sequence: some View {
        HStack(spacing: 8) {
            ForEach(0..<4) { index in
                VStack(spacing: 5) {
                    Text("\(index + 1)").font(.caption)
                    Text(index < session.attempts.count ? session.attempts[index].chosen.name : "?").font(.headline)
                }.frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(ColorTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Chord \(index + 1): \(index < session.attempts.count ? session.attempts[index].chosen.name : "not answered")")
            }
        }.accessibilityIdentifier("ear.sequence")
    }
    @ViewBuilder private var feedback: some View {
        if let attempt = session.attempts.last {
            VStack(alignment: .leading, spacing: 18) {
                Label(attempt.correct ? "You found it" : "Let’s tune your answer", systemImage: attempt.correct ? "checkmark.circle" : "ear")
                    .font(.title2.bold()).foregroundStyle(attempt.correct ? ColorTheme.primaryGreen : ColorTheme.warning)
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($focusedSection, equals: .feedback)
                Text("You chose \(attempt.chosen.name). The chord was \(attempt.expected.name)." ).font(.headline)
                Text(attempt.feedback).accessibilityIdentifier("ear.feedback")
                EarAction("Hear your choice: \(attempt.chosen.name)", id: "ear.replay.guess", enabled: !session.busy, secondary: true) { session.replay(chosen: true) }
                EarAction("Hear the answer: \(attempt.expected.name)", id: "ear.replay.answer", enabled: !session.busy, secondary: true) { session.replay(chosen: false) }
                if !attempt.qualityCorrect {
                    EarAction("Hear what the third changes", id: "ear.feedback.third", enabled: !session.busy, secondary: true) { session.compareQuality() }
                    Text("Major first, then minor, on the answer’s root.").font(.caption).foregroundStyle(ColorTheme.textSecondary)
                }
                EarShapeView(chord: attempt.expected)
                Text("Play this shape, then listen for its bass note again.").foregroundStyle(ColorTheme.textSecondary)
                EarAction(session.attempts.count == 4 ? "See my progression" : "Find the next chord", id: "ear.next") { session.next() }
            }.earCard()
        }
    }
    private var recap: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Your progression").font(.title.bold()).accessibilityIdentifier("ear.recap").accessibilityAddTraits(.isHeader).accessibilityFocused($focusedSection, equals: .recap)
            Text("\(session.attempts.filter(\.correct).count) of 4 first choices matched · \(session.independentCount) without hints or references")
                .foregroundStyle(ColorTheme.primaryGreen)
            EarAction("Hear my sequence", id: "ear.recap.guess", enabled: !session.busy, secondary: true) { session.replay(chosen: true) }
            EarAction("Hear the original sequence", id: "ear.recap.answer", enabled: !session.busy, secondary: true) { session.replay(chosen: false) }
            ForEach(Array(session.attempts.enumerated()), id: \.offset) { index, attempt in
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(index + 1). \(attempt.chosen.name) → \(attempt.expected.name)").font(.headline)
                    Text("Root \(attempt.rootCorrect ? "matched" : "to practice") · Quality \(attempt.qualityCorrect ? "matched" : "to practice")\(attempt.assisted ? " · With practice support" : "")").font(.subheadline)
                    EarShapeView(chord: attempt.expected)
                }.earCard()
            }
            Text("Now play the four shapes in order. Can you find them again without looking? These exercises are a starting point; try the same root-first approach with music you know.").foregroundStyle(ColorTheme.textSecondary)
            EarAction(session.lessonIndex == 2 ? "Try a fresh progression" : "Next lesson", id: "ear.next-lesson") { session.nextLesson() }
            NavigationLink("Take it into a blues jam") { JamPracticeView() }.font(.headline).frame(minHeight: 48)
        }
    }
}

struct EarShapeView: View {
    let chord: EarChord
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        if let frets = chord.frets {
            VStack(alignment: .leading, spacing: 10) {
                Text("Play \(chord.name)").font(.headline)
                Text("Low E → high E · × mute · 0 open").font(.caption).foregroundStyle(ColorTheme.textSecondary)
                if size.isAccessibilitySize {
                    Text(zip(["Low E", "A", "D", "G", "B", "High E"], frets).map { "\($0.0): \($0.1.map { String($0) } ?? "mute")" }.joined(separator: "; "))
                } else {
                    HStack(spacing: 4) {
                        ForEach(0..<6) { index in
                            VStack(spacing: 8) {
                                Text(["E", "A", "D", "G", "B", "e"][index]).font(.caption)
                                Text(frets[index].map(String.init) ?? "×").font(.title3.monospaced().bold())
                            }.frame(maxWidth: .infinity).padding(.vertical, 12).background(ColorTheme.background, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(chord.name) frets from low E to high E: \(frets.map { $0.map(String.init) ?? "mute" }.joined(separator: ", "))")
                }
            }
        }
    }
}
struct EarAction: View {
    let title: String
    let id: String
    var enabled = true
    var secondary = false
    let action: () -> Void
    init(_ title: String, id: String, enabled: Bool = true, secondary: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.id = id; self.enabled = enabled; self.secondary = secondary; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 48).padding(10)
                .foregroundStyle(secondary ? ColorTheme.primaryGreen : ColorTheme.background)
                .background(secondary ? ColorTheme.surfaceSecondary : ColorTheme.primaryGreen, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(StudioPressStyle()).disabled(!enabled).opacity(enabled ? 1 : 0.55).accessibilityIdentifier(id)
    }
}
extension View {
    func earCard() -> some View { padding(20).background(ColorTheme.cardBackground, in: RoundedRectangle(cornerRadius: 20)) }
}
