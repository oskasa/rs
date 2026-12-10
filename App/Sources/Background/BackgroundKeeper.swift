import AVFoundation

/// Keeps the app process awake in the background by playing silence.
///
/// Only runs while a generation job is being watched. The session mixes with other audio,
/// so YouTube or music keep playing; if another app interrupts us anyway, we restart
/// when the interruption ends.
@MainActor
final class BackgroundKeeper {
    static let shared = BackgroundKeeper()

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var wanted = false
    private(set) var isRunning = false

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let ended = raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .ended
            Task { @MainActor in
                guard let self else { return }
                if ended { self.restartIfWanted() } else { self.isRunning = false }
            }
        }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.restartIfWanted() }
        }
    }

    func start() {
        wanted = true
        guard !isRunning else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 22_050)
            else { return }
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
            teardown()
        }
    }

    func stop() {
        wanted = false
        teardown()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func restartIfWanted() {
        guard wanted else { return }
        teardown()
        start()
    }

    private func teardown() {
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        isRunning = false
    }
}
