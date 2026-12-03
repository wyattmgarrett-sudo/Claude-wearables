import AVFoundation

/// Speaks agent replies. Pause freezes speech immediately (the "pause" gesture must not wait for the AI).
final class Speaker {
    private let synth = AVSpeechSynthesizer()

    func say(_ text: String) {
        synth.stopSpeaking(at: .immediate)
        synth.speak(AVSpeechUtterance(string: text))
    }
    func pause() { synth.pauseSpeaking(at: .immediate) }
    func resume() { synth.continueSpeaking() }
    func stop() { synth.stopSpeaking(at: .immediate) }
}
