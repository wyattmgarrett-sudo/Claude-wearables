import AVFoundation
import Speech

/// Turns audio buffers (from the iPhone mic or the neckband) into text using
/// Apple's on-device speech recognition when available.
@MainActor
final class Transcriber: ObservableObject {
    @Published private(set) var partial = ""

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    // Audio arrives on a real-time audio thread, so the request is guarded by
    // a lock (not the main actor) to keep buffers in order.
    private let requestLock = NSLock()
    nonisolated(unsafe) private var _request: SFSpeechAudioBufferRecognitionRequest?
    private var request: SFSpeechAudioBufferRecognitionRequest? {
        get { requestLock.lock(); defer { requestLock.unlock() }; return _request }
        set { requestLock.lock(); _request = newValue; requestLock.unlock() }
    }
    private var task: SFSpeechRecognitionTask?
    private var finalContinuation: CheckedContinuation<String, Never>?
    private var latest = ""

    static func requestPermission() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    func start() {
        cancel()
        partial = ""
        latest = ""
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if recognizer?.supportsOnDeviceRecognition == true {
            req.requiresOnDeviceRecognition = true
        }
        request = req
        task = recognizer?.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            Task { @MainActor in
                guard let self else { return }
                if let text {
                    self.latest = text
                    self.partial = text
                }
                if isFinal || error != nil {
                    self.finalContinuation?.resume(returning: self.latest)
                    self.finalContinuation = nil
                }
            }
        }
    }

    /// Thread-safe: called from audio threads.
    nonisolated func append(_ buffer: AVAudioPCMBuffer) {
        requestLock.lock()
        let req = _request
        requestLock.unlock()
        req?.append(buffer)
    }

    /// Stop listening and wait (briefly) for the final transcript.
    func finish() async -> String {
        guard request != nil else { return latest }
        request?.endAudio()
        let text = await withCheckedContinuation { (cont: CheckedContinuation<String, Never>) in
            finalContinuation = cont
            // Don't hang if the recognizer never sends a final result.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if let c = self.finalContinuation {
                    self.finalContinuation = nil
                    c.resume(returning: self.latest)
                }
            }
        }
        request = nil
        task = nil
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func cancel() {
        task?.cancel()
        task = nil
        request = nil
        if let c = finalContinuation {
            finalContinuation = nil
            c.resume(returning: latest)
        }
    }
}

/// Keeps a copy of the last thing you said so you can play it back and hear
/// exactly what the microphone picked up (the "can it hear me?" test).
final class UtteranceRecorder: @unchecked Sendable {  // all state is behind `lock`
    private var samples: [Int16] = []
    private var sampleRate: Double = 16_000
    private let lock = NSLock()

    func reset() {
        lock.lock(); samples.removeAll(keepingCapacity: true); lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return }
        var chunk = [Int16](repeating: 0, count: frames)
        if let f = buffer.floatChannelData?[0] {
            for i in 0..<frames { chunk[i] = Int16(max(-1, min(1, f[i])) * 32767) }
        } else if let s = buffer.int16ChannelData?[0] {
            for i in 0..<frames { chunk[i] = s[i] }
        } else {
            return
        }
        lock.lock()
        sampleRate = buffer.format.sampleRate
        samples.append(contentsOf: chunk)
        lock.unlock()
    }

    var duration: Double {
        lock.lock(); defer { lock.unlock() }
        return Double(samples.count) / sampleRate
    }

    /// 16-bit mono WAV of the last utterance.
    func wavData() -> Data? {
        lock.lock(); let s = samples; let rate = UInt32(sampleRate); lock.unlock()
        guard !s.isEmpty else { return nil }
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let dataSize = UInt32(s.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36) + dataSize)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(rate); put(rate * 2); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: Array("data".utf8)); put(dataSize)
        s.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}
