import Foundation

enum EarTimbre: Sendable { case pluck, bass, tick }
struct EarSoundEvent: Sendable {
    let time: Double
    let notes: [Int]
    let length: Double
    let level: Double
    var timbre: EarTimbre = .pluck
}
struct EarPhrase: Sendable {
    let events: [EarSoundEvent]
    let duration: Double
    static func chord(_ chord: EarChord) -> Self {
        .init(events: [.init(time: 0, notes: chord.notes, length: 1.4, level: 0.55)], duration: 1.55)
    }
    static func root(_ root: EarRoot) -> Self {
        .init(events: [.init(time: 0, notes: [root.midi], length: 1.2, level: 0.45)], duration: 1.35)
    }
    /// Same root, register and voicing: only the third moves. Major first, then minor.
    static func qualityContrast(_ root: EarRoot) -> Self {
        .init(events: [EarQuality.major, .minor].enumerated().map {
            .init(time: Double($0.offset) * 1.8, notes: $0.element.intervals.map { root.midi + 12 + $0 }, length: 1.5, level: 0.55)
        }, duration: 3.6)
    }
    static func progression(_ chords: [EarChord]) -> Self {
        .init(events: chords.enumerated().map { .init(time: Double($0.offset) * 1.6, notes: $0.element.notes, length: 1.4, level: 0.55) }, duration: Double(chords.count) * 1.6)
    }
    static func blues(tempo: Int, startingBar: Int = 0) -> Self {
        let beat = 60.0 / Double(BluesForm.tempos.contains(tempo) ? tempo : 80)
        let start = min(11, max(0, startingBar))
        var events: [EarSoundEvent] = (0..<4).map {
            .init(time: Double($0) * beat, notes: [0], length: 0.06, level: $0 == 0 ? 0.5 : 0.32, timbre: .tick)
        }
        for bar in start..<12 {
            let chord = BluesForm.chords[bar]
            for pulse in 0..<4 {
                let time = Double(4 + (bar - start) * 4 + pulse) * beat
                if pulse % 2 == 0 {
                    events.append(.init(time: time, notes: [chord.root.midi], length: beat * 0.85, level: 0.32, timbre: .bass))
                }
                events.append(.init(time: time + 0.012, notes: chord.notes, length: beat * 0.7, level: pulse % 2 == 0 ? 0.36 : 0.27))
                if pulse % 2 == 1 {
                    events.append(.init(time: time, notes: [0], length: 0.045, level: 0.17, timbre: .tick))
                }
            }
        }
        return .init(events: events, duration: Double(4 + (12 - start) * 4) * beat)
    }
}

/// Original deterministic plucked-string synthesis. Exact harmonic frequencies avoid delay-line detuning.
/// Mono PCM, authored in memory: no downloads, recorded samples or microphone input.
enum EarPracticeSound {
    static let sampleRate = 22_050
    static func render(_ phrase: EarPhrase) -> Data {
        let count = max(0, Int(ceil(phrase.duration * Double(sampleRate))))
        var mix = [Double](repeating: 0, count: count)
        for (eventIndex, event) in phrase.events.enumerated() {
            guard !event.notes.isEmpty, event.length > 0 else { continue }
            if event.timbre == .tick {
                var state = UInt64(eventIndex + 1) &* 6364136223846793005
                var lowpass = 0.0
                let start = max(0, Int(event.time * Double(sampleRate)))
                let end = min(count, start + Int(event.length * Double(sampleRate)))
                guard start < end else { continue }
                for i in start..<end {
                    state = state &* 6364136223846793005 &+ 1442695040888963407
                    let noise = Double(state >> 40) / 8388608 - 1
                    lowpass = lowpass * 0.65 + noise * 0.35
                    let t = Double(i - start) / Double(sampleRate)
                    mix[i] += lowpass * exp(-t * 160) * min(1, t * 1500) * event.level
                }
                continue
            }
            for (string, midi) in event.notes.enumerated() {
                let offset = max(0, Int((event.time + (event.notes.count > 1 ? Double(string) * 0.007 : 0)) * Double(sampleRate)))
                let length = min(Int(event.length * Double(sampleRate)), count - offset)
                guard length > 0 else { continue }
                let frequency = 440 * pow(2, Double(midi - 69) / 12)
                let harmonics = event.timbre == .bass ? 3 : 8
                let level = event.level * 0.8 / sqrt(Double(event.notes.count))
                // Higher harmonics fade faster, giving the attack brightness and the sustain warmth.
                for harmonic in 1...harmonics where frequency * Double(harmonic) < Double(sampleRate) * 0.45 {
                    let h = Double(harmonic)
                    let angle = 2 * Double.pi * frequency * h / Double(sampleRate)
                    let stepSin = sin(angle), stepCos = cos(angle)
                    var sine = 0.0, cosine = 1.0
                    var amplitude = level / pow(h, event.timbre == .bass ? 2.2 : 1.4)
                    let decay = exp(-(event.timbre == .bass ? 2.5 + h * 0.4 : 1.7 + h * 0.9) / Double(sampleRate))
                    for index in 0..<length {
                        let attack = min(1, Double(index) / (Double(sampleRate) * 0.005))
                        let tail = min(1, Double(length - index) / (Double(sampleRate) * 0.02))
                        mix[offset + index] += sine * amplitude * attack * tail
                        let next = sine * stepCos + cosine * stepSin
                        cosine = cosine * stepCos - sine * stepSin; sine = next
                        amplitude *= decay
                    }
                }
            }
        }
        var result = Data("RIFF".utf8)
        func u32(_ n: UInt32) { var v = n.littleEndian; withUnsafeBytes(of: &v) { result.append(contentsOf: $0) } }
        func u16(_ n: UInt16) { var v = n.littleEndian; withUnsafeBytes(of: &v) { result.append(contentsOf: $0) } }
        u32(UInt32(36 + count * 2)); result.append(Data("WAVEfmt ".utf8)); u32(16)
        u16(1); u16(1); u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        result.append(Data("data".utf8)); u32(UInt32(count * 2))
        // One linear gain for the phrase preserves chord intervals without saturation products.
        // Normal content keeps a fixed level; unexpected overlap is attenuated before PCM conversion.
        let peak = mix.reduce(0.0) { max($0, abs($1)) }
        let gain = min(0.95, 0.94 / max(0.001, peak))
        for sample in mix { u16(UInt16(bitPattern: Int16(sample * gain * 32767))) }
        return result
    }
}
