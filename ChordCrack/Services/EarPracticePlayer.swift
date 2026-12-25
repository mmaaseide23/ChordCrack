import Foundation
import AVFoundation

@MainActor protocol EarPlaying: AnyObject {
    func play(_ phrase: EarPhrase, time: @escaping (Double) -> Void, completion: @escaping (Bool) -> Void)
    func stop()
}

/// Playback time is the jam's clock. A render or interrupted playback never completes a lesson.
@MainActor final class EarPracticePlayer: NSObject, EarPlaying, AVAudioPlayerDelegate {
    static func make() -> EarPlaying {
        #if DEBUG
        if DesignDemo.isEnabled && ProcessInfo.processInfo.arguments.contains("--ear-silent-preview") {
            return SilentEarPracticePlayer()
        }
        #endif
        return EarPracticePlayer()
    }
    private var player: AVAudioPlayer?
    private var ownsAudioSession = false
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var completion: ((Bool) -> Void)?
    private var lastTime: ((Double) -> Void)?

    func play(_ phrase: EarPhrase, time: @escaping (Double) -> Void, completion: @escaping (Bool) -> Void) {
        stop()
        let token = generation
        self.completion = completion
        self.lastTime = time
        task = Task { [weak self] in
            let data = await Task.detached(priority: .userInitiated) { EarPracticeSound.render(phrase) }.value
            guard let self, self.generation == token, !Task.isCancelled else { return }
            do {
                let player = try AVAudioPlayer(data: data)
                player.delegate = self
                #if DEBUG
                // Real render, AVAudioPlayer and audio clock; muted only for native pipeline tests.
                if DesignDemo.isEnabled && ProcessInfo.processInfo.arguments.contains("--ear-muted-audio-check") { player.volume = 0 }
                #endif
                guard player.prepareToPlay() else { throw URLError(.cannotDecodeContentData) }
                #if os(iOS)
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try AVAudioSession.sharedInstance().setActive(true)
                self.ownsAudioSession = true
                #endif
                self.player = player
                guard player.play() else { throw URLError(.cannotDecodeContentData) }
                time(0)
                while !Task.isCancelled, self.generation == token {
                    time(player.currentTime)
                    try await Task.sleep(for: .milliseconds(40))
                }
            } catch {
                guard self.generation == token, !Task.isCancelled else { return }
                self.finish(false)
            }
        }
    }
    func stop() {
        generation = UUID()
        task?.cancel(); task = nil
        player?.stop(); player = nil
        completion = nil; lastTime = nil
        #if os(iOS)
        if ownsAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            ownsAudioSession = false
        }
        #endif
    }
    private func finish(_ success: Bool) {
        let callback = completion
        if success, let player { lastTime?(player.duration) }
        stop()
        callback?(success)
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.finish(flag)
        }
    }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.finish(false)
        }
    }
}

#if DEBUG
/// Explicit UI-test fixture. Never creates an audio session or an AVAudioPlayer.
@MainActor private final class SilentEarPracticePlayer: EarPlaying {
    private var task: Task<Void, Never>?
    func play(_ phrase: EarPhrase, time: @escaping (Double) -> Void, completion: @escaping (Bool) -> Void) {
        stop()
        task = Task {
            let speed = phrase.duration > 10 ? 1.0 : 8.0
            var elapsed = 0.0
            while elapsed < phrase.duration {
                guard !Task.isCancelled else { return }
                time(elapsed)
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                elapsed += 0.05 * speed
            }
            guard !Task.isCancelled else { return }
            time(phrase.duration); completion(true)
        }
    }
    func stop() { task?.cancel(); task = nil }
}
#endif
