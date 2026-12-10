import AVFoundation

/// Keeps the app process awake in the background by playing silence.
///
/// Only runs while a generation job is being watched. The session mixes with other audio,
/// so YouTube or music keep playing. It restarts itself after an interruption ends, after
/// the media services reset, and when the audio route or hardware format changes
/// (AirPods, car Bluetooth), because AVAudioEngine stops on its own in those cases.
@MainActor
final class BackgroundKeeper {
    static let shared = BackgroundKeeper()

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var wanted = false
    private var sessionActivated = false
    private(set) var isRunning = false

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let ended = raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .ended
            MainActor.assumeIsolated {
                guard let self else { return }
                if ended { self.restartIfWanted() } else { self.teardownEngine() }
            }
        }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartIfWanted() }
        }
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartIfWanted() }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.wanted, self.engine?.isRunning != true else { return }
                self.restartIfWanted()
            }
        }
    }

    func start() {
        wanted = true
        guard !isRunning else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            sessionActivated = true

            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 22_050)
            else { throw CocoaError(.featureUnsupported) }
            buffer.frameLength = buffer.frameCapacity
            if let samples = buffer.floatChannelData?[0] {
                samples.update(repeating: 0, count: Int(buffer.frameLength))
            }
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            player.play()

            self.engine = engine
            self.player = player
            isRunning = true
        } catch {
            teardownEngine()
            deactivateSession()
        }
    }

    func stop() {
        wanted = false
        teardownEngine()
        deactivateSession()
    }

    private func restartIfWanted() {
        guard wanted else { return }
        teardownEngine()
        start()
    }

    private func teardownEngine() {
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        isRunning = false
    }

    /// Only undo what `start()` did, so returning to the app never disturbs other audio.
    private func deactivateSession() {
        guard sessionActivated else { return }
        sessionActivated = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
