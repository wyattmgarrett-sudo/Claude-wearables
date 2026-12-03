import AVFoundation

/// Speaks Claude's reply sentence by sentence as it streams in, through
/// whatever audio output is active (earbuds/AirPods when connected).
@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isSpeaking = false

    private let synth = AVSpeechSynthesizer()
    private var pending = ""
    private var queued = 0
    private lazy var voice: AVSpeechSynthesisVoice? = Self.bestVoice()

    override init() {
        super.init()
        synth.delegate = self
    }

    /// Feed streamed text; complete sentences are spoken right away.
    func feed(_ text: String) {
        pending += text
        while let range = pending.range(of: #"[.!?]["')\]]?\s"#, options: .regularExpression) {
            let sentence = String(pending[..<range.upperBound])
            pending.removeSubrange(..<range.upperBound)
            speak(sentence)
        }
    }

    /// Speak whatever is left over at the end of a reply.
    func flush() {
        let rest = pending
        pending = ""
        speak(rest)
    }

    func speak(_ raw: String) {
        let text = Self.clean(raw)
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        queued += 1
        isSpeaking = true
        synth.speak(utterance)
    }

    func stop() {
        pending = ""
        queued = 0
        synth.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in
            self.queued = max(0, self.queued - 1)
            if self.queued == 0 { self.isSpeaking = false }
        }
    }

    /// Strip markdown so the voice doesn't read out asterisks and pound signs.
    private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"[*_#`>]+"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Prefer the nicest installed English voice. Download "Premium" or
    /// "Enhanced" voices in iOS Settings > Accessibility > Spoken Content > Voices.
    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" }
        return english.first(where: { $0.quality == .premium })
            ?? english.first(where: { $0.quality == .enhanced })
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}
