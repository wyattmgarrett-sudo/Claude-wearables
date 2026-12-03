import AVFoundation
import SwiftUI
import UIKit

/// One line in the on-screen conversation log.
struct LogEntry: Identifiable {
    enum Role { case you, claude, system }
    let id = UUID()
    let role: Role
    var text: String
    var image: UIImage?
}

/// Orchestrates the whole loop:
///   listen (iPhone mic or neckband mic) -> transcribe -> Claude (can call
///   `take_photo` to see what you see) -> speak the reply as it streams.
@MainActor
final class Assistant: ObservableObject {
    enum Phase: String {
        case idle = "Ready"
        case listening = "Listening…"
        case thinking = "Thinking…"
        case speaking = "Speaking"
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var log: [LogEntry] = []
    @Published private(set) var lastPhoto: UIImage?
    @Published var errorMessage: String?

    let settings = AppSettings()
    let neckband = NeckbandBLE()
    let transcriber = Transcriber()
    let speaker = Speaker()

    private let claude = ClaudeClient()
    private let phoneMic = PhoneMic()
    private let phoneCamera = PhoneCamera()
    private let recorder = UtteranceRecorder()
    private var player: AVAudioPlayer?
    private var messages: [[String: Any]] = []
    private var permissionsRequested = false
    private var currentTask: Task<Void, Never>?

    private let systemPrompt = """
    You are a hands-free assistant speaking to the user through a wearable \
    (a neckband with a camera and microphone, or their iPhone while testing). \
    Everything you write is read aloud by text-to-speech, so:
    - Answer in plain spoken sentences. No markdown, lists, headings, emoji, or URLs.
    - Keep it short: usually one to three sentences. Give more detail only when asked.
    - Use the take_photo tool whenever the question depends on what the user is \
    looking at or what's in front of them ("what is this", "read this", "which one"). \
    The camera sits at chest height facing forward, so if the photo misses the \
    subject, say so and ask them to adjust.
    - The user is often walking around, so if something is unclear, ask one quick question.
    """

    private var tools: [[String: Any]] {
        [[
            "name": "take_photo",
            "description": "Take a photo with the user's wearable camera, which faces forward from their chest, and look at it. Use this whenever answering depends on what the user is looking at or what is in front of them.",
            "input_schema": [
                "type": "object",
                "properties": [
                    "reason": ["type": "string", "description": "A few words on what you're looking for."]
                ],
                "additionalProperties": false,
            ],
        ]]
    }

    init() {
        configureAudioSession()
        neckband.onAudio = { [weak self] buffer in
            guard let self, self.phase == .listening, self.settings.source == .neckband else { return }
            self.transcriber.append(buffer)
            self.recorder.append(buffer)
        }
        neckband.onEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case .buttonShort:
                if self.phase == .listening { self.finishListening(withPhoto: false) } else { self.startListening() }
            case .buttonLong:
                if self.phase == .listening { self.finishListening(withPhoto: true) } else { self.startListening() }
            case .none:
                break
            }
        }
        if settings.source == .neckband { neckband.connect() }
    }

    // MARK: - Listening

    func startListening() {
        Task { await requestPermissionsIfNeeded() }
        currentTask?.cancel()
        speaker.stop()
        errorMessage = nil
        recorder.reset()
        transcriber.start()
        phase = .listening

        switch settings.source {
        case .phone:
            do {
                let transcriber = self.transcriber
                let recorder = self.recorder
                try phoneMic.start { buffer in
                    transcriber.append(buffer)
                    recorder.append(buffer)
                }
            } catch {
                fail("Couldn't start the iPhone mic: \(error.localizedDescription)")
            }
        case .neckband:
            guard neckband.isConnected else {
                fail("The neckband isn't connected. Connect it, or switch to iPhone mode.")
                return
            }
            neckband.startAudio()
        }
    }

    /// Stop listening and send what was heard to Claude.
    /// `withPhoto` forces a photo to be attached ("look and ask").
    func finishListening(withPhoto: Bool) {
        guard phase == .listening else { return }
        phoneMic.stop()
        if settings.source == .neckband { neckband.stopAudio() }
        phase = .thinking
        currentTask = Task {
            let text = await transcriber.finish()
            guard !text.isEmpty else {
                phase = .idle
                log.append(LogEntry(role: .system, text: "Didn't catch anything. Hold the button while you talk."))
                return
            }
            await ask(text, withPhoto: withPhoto)
        }
    }

    /// Typed input; handy for testing without talking.
    func send(text: String, withPhoto: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        speaker.stop()
        phase = .thinking
        currentTask = Task { await ask(trimmed, withPhoto: withPhoto) }
    }

    func newConversation() {
        currentTask?.cancel()
        speaker.stop()
        messages.removeAll()
        log.removeAll()
        phase = .idle
    }

    func stopEverything() {
        currentTask?.cancel()
        speaker.stop()
        phoneMic.stop()
        if settings.source == .neckband { neckband.stopAudio() }
        transcriber.cancel()
        phase = .idle
    }

    // MARK: - Claude loop

    private func ask(_ text: String, withPhoto: Bool) async {
        let historyCountBefore = messages.count
        var userContent: [[String: Any]] = []
        var shownImage: UIImage?
        if withPhoto {
            do {
                let jpeg = try await takePhoto()
                userContent.append(Self.imageBlock(jpeg))
                shownImage = UIImage(data: jpeg)
            } catch {
                log.append(LogEntry(role: .system, text: "Photo failed: \(error.localizedDescription)"))
            }
        }
        userContent.append(["type": "text", "text": text])
        log.append(LogEntry(role: .you, text: text, image: shownImage))
        messages.append(["role": "user", "content": userContent])

        let config = ClaudeClient.Config(apiKey: settings.apiKey, model: settings.model, effort: settings.effort)

        do {
            // Tool loop: Claude may ask for a photo, then answer.
            for _ in 0..<4 {
                try Task.checkCancellation()
                var replyIndex: Int?
                let result = try await claude.streamTurn(
                    config: config, system: systemPrompt, tools: tools, messages: messages
                ) { [weak self] delta in
                    guard let self else { return }
                    if replyIndex == nil {
                        self.log.append(LogEntry(role: .claude, text: ""))
                        replyIndex = self.log.count - 1
                    }
                    if let i = replyIndex { self.log[i].text += delta }
                    self.phase = .speaking
                    self.speaker.feed(delta)
                }
                speaker.flush()
                messages.append(["role": "assistant", "content": result.content])

                if result.stopReason == "refusal" {
                    speaker.speak("Sorry, I can't help with that one.")
                    break
                }
                guard result.stopReason == "tool_use" else { break }

                // Run every tool call, then send all results back in one message.
                var toolResults: [[String: Any]] = []
                for block in result.content where block["type"] as? String == "tool_use" {
                    guard let id = block["id"] as? String else { continue }
                    toolResults.append(await runTool(id: id, name: block["name"] as? String ?? ""))
                }
                messages.append(["role": "user", "content": toolResults])
                phase = .thinking
            }
        } catch {
            if !(error is CancellationError) { fail(error.localizedDescription) }
            // Keep the conversation valid for the next request: roll back this
            // whole exchange if it didn't finish cleanly (e.g. a dangling tool call).
            if messages.count > historyCountBefore,
               messages.last?["role"] as? String != "assistant" {
                messages.removeSubrange(historyCountBefore...)
            }
        }
        await waitForSpeechToFinish()
        if phase != .listening { phase = .idle }
    }

    private func runTool(id: String, name: String) async -> [String: Any] {
        guard name == "take_photo" else {
            return ["type": "tool_result", "tool_use_id": id, "is_error": true,
                    "content": "Unknown tool \(name)"]
        }
        do {
            let jpeg = try await takePhoto()
            log.append(LogEntry(role: .system, text: "📷 Claude took a photo", image: UIImage(data: jpeg)))
            return ["type": "tool_result", "tool_use_id": id,
                    "content": [Self.imageBlock(jpeg), ["type": "text", "text": "Photo taken just now."]]]
        } catch {
            log.append(LogEntry(role: .system, text: "Photo failed: \(error.localizedDescription)"))
            return ["type": "tool_result", "tool_use_id": id, "is_error": true,
                    "content": "The camera failed: \(error.localizedDescription)"]
        }
    }

    private func waitForSpeechToFinish() async {
        while speaker.isSpeaking && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
    }

    // MARK: - Camera

    /// Photo from the active source, resized for Claude.
    func takePhoto() async throws -> Data {
        let raw: Data
        switch settings.source {
        case .phone: raw = try await phoneCamera.capture()
        case .neckband: raw = try await neckband.capturePhoto(sizeCode: settings.neckbandPhotoSize)
        }
        let jpeg = ImageUtil.prepareForClaude(raw) ?? raw
        lastPhoto = UIImage(data: jpeg)
        return jpeg
    }

    private static func imageBlock(_ jpeg: Data) -> [String: Any] {
        ["type": "image",
         "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]]
    }

    // MARK: - Hardware self-tests ("can it see / hear / speak?")

    func testCamera() {
        Task {
            await requestPermissionsIfNeeded()
            do {
                _ = try await takePhoto()
                log.append(LogEntry(role: .system, text: "Camera test OK", image: lastPhoto))
            } catch {
                fail("Camera test failed: \(error.localizedDescription)")
            }
        }
    }

    func playLastRecording() {
        guard let wav = recorder.wavData() else {
            fail("Nothing recorded yet. Hold the talk button and say something first.")
            return
        }
        do {
            player = try AVAudioPlayer(data: wav)
            player?.play()
            log.append(LogEntry(role: .system,
                                text: String(format: "Playing back %.1f s of what the mic heard", recorder.duration)))
        } catch {
            fail("Playback failed: \(error.localizedDescription)")
        }
    }

    func testSpeaker() {
        speaker.speak("Hey, this is your assistant. If you can hear me, the speaker works.")
    }

    // MARK: - Setup

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // Play through earbuds (A2DP) when connected, else the loud speaker;
            // record from the iPhone mic.
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            errorMessage = "Audio session error: \(error.localizedDescription)"
        }
    }

    private func requestPermissionsIfNeeded() async {
        guard !permissionsRequested else { return }
        permissionsRequested = true
        _ = await PhoneMic.requestPermission()
        _ = await Transcriber.requestPermission()
        if settings.source == .phone { _ = await PhoneCamera.requestPermission() }
    }

    private func fail(_ message: String) {
        errorMessage = message
        log.append(LogEntry(role: .system, text: "⚠️ \(message)"))
        phoneMic.stop()
        transcriber.cancel()
        phase = .idle
    }
}
