import Foundation
@main struct Audit {
    static func samples(_ wav: Data) -> [Double] {
        stride(from: 44, to: wav.count, by: 2).map { Double(Int16(bitPattern: UInt16(wav[$0]) | UInt16(wav[$0 + 1]) << 8)) / 32767 }
    }
    static func amplitude(_ values: [Double], _ frequency: Double) -> Double {
        let angle = 2 * Double.pi * frequency / 22050
        let coefficient = 2 * cos(angle)
        var previous = 0.0, older = 0.0
        for (index, value) in values.enumerated() {
            let window = 0.5 - 0.5 * cos(2 * Double.pi * Double(index) / Double(values.count - 1))
            let next = value * window + coefficient * previous - older
            older = previous; previous = next
        }
        return previous * previous + older * older - coefficient * previous * older
    }
    static func main() throws {
        let out = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for root in EarRoot.allCases {
            let wav = EarPracticeSound.render(.root(root)); let pcm = samples(wav)
            let window = Array(pcm[Int(0.08 * 22050)..<Int(0.8 * 22050)])
            let expected = 440 * pow(2, Double(root.midi - 69) / 12)
            let best = stride(from: -20.0, through: 20.0, by: 0.5).max { amplitude(window, expected * pow(2, $0 / 1200)) < amplitude(window, expected * pow(2, $1 / 1200)) }!
            precondition(abs(best) <= 2, "detuned root \(root.rawValue)")
            print("Root \(root.rawValue): measured fundamental within \(best) cents of \(expected) Hz")
            try wav.write(to: out.appendingPathComponent("root-\(root.rawValue).wav"))
        }
        let phrases: [(String, EarPhrase)] = (EarRoot.allCases.flatMap { root in [EarQuality.major, .minor].map { EarChord(root: root, quality: $0) } } + EarChord.blues).map { ($0.name, .chord($0)) } + [("contrast-A", .qualityContrast(.a))] + BluesForm.tempos.map { ("jam-\($0)", .blues(tempo: $0)) }
        for (name, phrase) in phrases {
            let started = Date(); let wav = EarPracticeSound.render(phrase); let elapsed = Date().timeIntervalSince(started)
            let pcm = samples(wav), peak = pcm.map(abs).max()!, rms = sqrt(pcm.reduce(0) { $0 + $1 * $1 } / Double(pcm.count))
            let dc = pcm.reduce(0, +) / Double(pcm.count)
            precondition(peak < 0.94 && peak > 0.15 && abs(dc) < 0.002, "invalid signal \(name)")
            precondition(rms > 0.025 && rms < 0.3, "unexpected level \(name)")
            precondition(pcm.suffix(200).map(abs).max()! < 0.001, "tail not silent \(name)")
            print(String(format: "%@: peak %.3f, RMS %.1f dBFS, DC %.6f, render %.3fs / %.1fs audio", name, peak, 20 * log10(rms), dc, elapsed, phrase.duration))
            try wav.write(to: out.appendingPathComponent(name + ".wav"))
        }
        print("PASS original audio tuning, signal level, headroom, silent tail and render audit. No audio played.")
    }
}
