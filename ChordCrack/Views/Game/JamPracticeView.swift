import SwiftUI
import AVFoundation

struct JamPracticeView: View {
    @StateObject private var session = JamPracticeSession()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var size
    @AccessibilityFocusState private var recapFocused: Bool
    var body: some View {
        ScrollViewReader { scroll in
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("12-BAR BLUES · KEY OF A").font(.caption.bold()).foregroundStyle(ColorTheme.blues).id("jam-top")
                Text("Stay in the jam").font(session.phase == .ready ? .largeTitle.bold() : .title2.bold())
                if session.phase == .ready { setup }
                else if session.phase == .recap { recap }
                else { playing }
                if let error = session.error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(ColorTheme.warning) }
            }.padding(24).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }.background(ColorTheme.background).foregroundStyle(ColorTheme.textPrimary)
            .navigationTitle("Jam practice").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Pause") { session.pause() }
                .disabled(session.phase != .playing && session.phase != .counting && session.phase != .preparing).accessibilityIdentifier("jam.pause") } }
            .onChange(of: scenePhase) { _, value in if value != .active { session.pause() } }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            if (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue { session.pause() }
        }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
                if (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { session.pause() }
            }
            .onDisappear { session.stop() }
            .onChange(of: session.phase) { _, phase in
                if phase == .ready || phase == .preparing || phase == .paused || phase == .recap { scroll.scrollTo("jam-top", anchor: .top) }
                if phase == .recap { recapFocused = true }
            }
        }
    }
    private var setup: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Hear the change. Find the chord. Keep going.").font(.title2.weight(.semibold))
            Text("Choose A7, D7 or E7, then hold that choice until the music moves. Switch within the first two beats of a change. There are six changes in this chorus.").foregroundStyle(ColorTheme.textSecondary)
            VStack(alignment: .leading, spacing: 16) {
                Text("Choose your support").font(.headline)
                ForEach([true, false], id: \.self) { guided in
                    Button { session.configure(guided: guided) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(guided ? "Guided" : "By ear", systemImage: session.guided == guided ? "checkmark.circle.fill" : "circle")
                                .font(.headline)
                            Text(guided ? "See the chord chart and cues." : "Keep chord names hidden.").font(.subheadline).foregroundStyle(ColorTheme.textSecondary)
                        }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).padding(14)
                            .background(ColorTheme.background, in: RoundedRectangle(cornerRadius: 12))
                    }.accessibilityIdentifier(guided ? "jam.mode.guided" : "jam.mode.ear").accessibilityAddTraits(session.guided == guided ? .isSelected : [])
                }
                Text("Tempo").font(.headline)
                ForEach(BluesForm.tempos, id: \.self) { tempo in
                    Button { session.configure(tempo: tempo) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: session.tempo == tempo ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22, weight: .semibold)).accessibilityHidden(true)
                            Text("\(tempo) BPM").fixedSize(horizontal: false, vertical: true)
                        }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }.accessibilityIdentifier("jam.tempo.\(tempo)").accessibilityAddTraits(session.tempo == tempo ? .isSelected : [])
                }
            }.earCard()
            EarAction("Start with a count-in", id: "jam.start") { session.start() }
            if session.guided {
                DisclosureGroup("Learn the form and chord shapes") {
                    chart
                    ForEach(EarChord.blues, id: \.self) { EarShapeView(chord: $0).earCard() }
                }.font(.headline)
            }
            Text("Original synthesized accompaniment · No microphone. Results reflect your chord choices, not your guitar performance.").font(.caption).foregroundStyle(ColorTheme.textSecondary)
        }
    }
    private var playing: some View {
        VStack(alignment: .leading, spacing: 20) {
            if session.phase == .paused {
                Text("Paused at bar \(session.bar + 1)").font(.title2.bold()).accessibilityIdentifier("jam.paused")
                Text("Resume with four count-in beats, then replay this bar. Your held chord and first switches stay recorded. Replaying a change does not open a new scoring window.").foregroundStyle(ColorTheme.textSecondary)
                EarAction("Resume with count-in", id: "jam.resume") { session.start() }
                EarAction("Start a fresh chorus", id: "jam.reset", secondary: true) { session.reset() }
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    Text(session.phase == .preparing ? "Preparing the band…" : session.phase == .counting ? "Count in · get ready" : "Bar \(session.bar + 1) of 12")
                        .font(.title2.bold()).accessibilityIdentifier("jam.position")
                    if session.phase == .preparing { ProgressView().tint(ColorTheme.blues) } else {
                    HStack(spacing: 12) {
                        ForEach(0..<4) { beat in
                            Text("\(beat + 1)").font(.headline.monospaced()).frame(maxWidth: .infinity, minHeight: 44)
                                .background(session.beat == beat ? ColorTheme.blues : ColorTheme.background, in: Capsule())
                                .foregroundStyle(session.beat == beat ? ColorTheme.background : ColorTheme.textSecondary)
                        }
                    }.accessibilityElement(children: .ignore).accessibilityLabel("Beat \(session.beat + 1) of 4")
                    }
                    if session.phase == .playing && (session.guided || session.recovering) {
                        Text(session.current.name).font(.largeTitle.bold()).foregroundStyle(ColorTheme.blues)
                        Text(session.guided ? BluesForm.cue(for: session.bar) : "Keep counting four beats. Rejoin on the next bar.").fixedSize(horizontal: false, vertical: true)
                        if session.recovering {
                            Text("Place revealed · This bar and the next are assisted").font(.caption).foregroundStyle(ColorTheme.warning)
                            if session.bar < 11 { Text("Next: \(BluesForm.chords[session.bar + 1].name)") }
                        }
                    } else {
                        Text(session.phase == .preparing ? "The count-in starts when the audio is ready." : session.phase == .counting ? "Listen for four clicks." : "Hold your chord. Switch when it moves.").font(.headline)
                    }
                }.earCard()
                if size.isAccessibilitySize {
                    VStack(spacing: 8) { chordChoices }
                } else {
                    HStack(spacing: 8) { chordChoices }
                }
                Text(session.heldChord.map { "Following \($0.name) · your choice stays held." } ?? "Choose the chord you hear to join in.")
                    .font(.subheadline).foregroundStyle(ColorTheme.textSecondary)
                Text("The first switch at each change is scored. You can correct your choice and keep playing.")
                    .font(.caption).foregroundStyle(ColorTheme.textSecondary)
                if !session.guided {
                    EarAction("Find my place", id: "jam.recover", enabled: session.phase == .playing, secondary: true) { session.recover() }
                }

            }
        }
    }
    private var chordChoices: some View {
        ForEach(EarChord.blues, id: \.self) { chord in
            Button { session.answer(chord) } label: {
                HStack(spacing: 8) {
                    if session.heldChord == chord { Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).accessibilityHidden(true) }
                    Text(chord.name).font(.title2.bold())
                }.frame(maxWidth: .infinity, minHeight: 60)
                    .background(session.heldChord == chord ? ColorTheme.blues.opacity(0.25) : ColorTheme.cardBackground, in: RoundedRectangle(cornerRadius: 14))
            }.disabled(session.phase != .playing).accessibilityIdentifier("jam.answer.\(chord.name)")
                .accessibilityAddTraits(session.heldChord == chord ? .isSelected : [])
        }
    }
    private var chart: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("The form · I / IV / V").font(.headline)
            Text("A7 is home (I), D7 is IV, E7 is V.").font(.subheadline).foregroundStyle(ColorTheme.textSecondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: size.isAccessibilitySize ? 2 : 4), spacing: 8) {
                ForEach(0..<12) { bar in
                    VStack(spacing: 6) {
                        Text("\(bar + 1)").font(.caption)
                        Text(BluesForm.chords[bar].name).font(.headline)
                    }.frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(session.phase == .playing && session.bar == bar ? ColorTheme.blues.opacity(0.25) : ColorTheme.background, in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel("Bar \(bar + 1), \(BluesForm.chords[bar].name)")
                }
            }
        }.earCard()
    }
    private var recap: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Your chorus").font(.title.bold()).accessibilityIdentifier("jam.recap")
                .accessibilityAddTraits(.isHeader).accessibilityFocused($recapFocused)
            Text("\(session.caughtChanges.count) of 6 changes caught").font(.title2).foregroundStyle(ColorTheme.blues)
            Text(session.guided ? "Guided practice · The chord cues were visible. Try by ear when you feel ready." : "\(session.independentCount) caught without revealed cues")
                .foregroundStyle(ColorTheme.textSecondary)
            Text("A change counts when your first switch reaches the right chord within its first two beats. This measures your choices, not your guitar playing.")
                .font(.subheadline).foregroundStyle(ColorTheme.textSecondary)
            ForEach(BluesForm.changeBars, id: \.self) { bar in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Bar \(bar + 1) · \(BluesForm.chords[bar - 1].name) → \(BluesForm.chords[bar].name)").font(.headline)
                        Text(session.changeFeedback(bar)).font(.subheadline).foregroundStyle(ColorTheme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: session.caughtChanges.contains(bar) ? "checkmark.circle" : "ear").accessibilityHidden(true)
                }.accessibilityElement(children: .combine)
            }
            Text("Your held choice matched at the end of \(session.correctCount) of 12 bars.").font(.subheadline)
            Text("Try the move to D7 at bar 5 first. Then listen for E7 at bar 9: the turnaround changes every bar. Keep counting four beats, even when you lose your place.").earCard()
            EarAction("Practice another chorus", id: "jam.again") { session.reset() }
        }
    }
}
