import AVFoundation
import Foundation

@MainActor
final class TestTonePlayer {
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var playbackID: UUID?

    func play(left: Bool, completion: @escaping @MainActor @Sendable () -> Void) -> Bool {
        stop()
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)

        let sampleRate = 44100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            return false
        }
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.35

        let duration = 0.28
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let channels = buffer.floatChannelData else {
            return false
        }
        buffer.frameLength = frameCount
        let frequency = left ? 659.25 : 523.25
        let leftGain: Float = left ? 0.9 : 0.0
        let rightGain: Float = left ? 0.0 : 0.9
        for frame in 0..<Int(frameCount) {
            let t = Double(frame) / sampleRate
            let envelope = Self.envelope(t: t, duration: duration)
            let sample = Float(sin(2 * Double.pi * frequency * t)) * envelope
            channels[0][frame] = sample * leftGain
            channels[1][frame] = sample * rightGain
        }

        do {
            try engine.start()
            let id = UUID()
            playbackID = id
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.playbackID == id else { return }
                    self.stop()
                    completion()
                }
            }
            self.engine = engine
            self.player = player
            player.play()
            return true
        } catch {
            stop()
            return false
        }
    }

    func stop() {
        playbackID = nil
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
    }

    private static func envelope(t: Double, duration: Double) -> Float {
        let attack = 0.02
        let release = 0.08
        if t < attack {
            return Float(t / attack)
        }
        if t > duration - release {
            return Float(max(0, (duration - t) / release))
        }
        return 1
    }
}
