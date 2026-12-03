import Foundation
import SwiftUI
import AppKit
import ClenchCore

struct LogEntry: Identifiable {
    enum Kind { case clench, gesture, command, reply, system, error }
    let id = UUID()
    let time = Date()
    let kind: Kind
    let text: String
}

enum Connection { case disconnected, connected }

struct BandInfo {
    var connection: Connection = .disconnected
    var status: BandStatus?
    var lastEvent: Date?
}

/// Everything the screen shows. Wraps the pure ClenchCore pieces (fusion, state machine, agent).
/// The Bluetooth layer, when it exists, should call `receive(event:)` and `receive(status:)`.
@MainActor
final class HubModel: ObservableObject {
    @Published var mode: Mode = .off
    @Published var left = BandInfo()
    @Published var right = BandInfo()
    @Published var log: [LogEntry] = []
    @Published var lastReply = ""
    @Published var thinking = false
    /// Something Claude wants to send or buy, waiting for a confirmation.
    @Published var proposal: String?
    /// True once the first go-ahead has been given and the second one will really send.
    @Published var confirmArmed = false
    @Published var confirmSecondsLeft = 0
    @Published var apiKey = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"] ?? ""
    @Published var demoBands = false { didSet { setDemoBands(demoBands) } }

    @Published var leftSignal = SignalBuffer()
    @Published var rightSignal = SignalBuffer()

    private var fusion = GestureFusion()
    private var demoSeq: UInt16 = 0
    private var demoBurstUntil: TimeInterval = 0
    private var machine = CommandStateMachine()
    private let speaker = Speaker()
    private var confirmDeadline: TimeInterval?
    private var ticker: Task<Void, Never>?

    var agent: Agent {
        apiKey.isEmpty ? MockAgent() : ClaudeAPIAgent(apiKey: apiKey)
    }
    var agentName: String { apiKey.isEmpty ? "Mock agent (no API key)" : "Claude API" }

    private func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start() {
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard let self else { return }
                self.handle(self.fusion.poll(at: self.now()))
                if self.demoBands { self.feedDemoSignal() }
                n += 1
                if n % 20 == 0 { self.oneSecondTick() }
            }
        }
    }

    private func oneSecondTick() {
        apply(machine.tick(at: now()))
        if let d = confirmDeadline {
            let left = Int((d - now()).rounded(.up))
            if left <= 0 {
                confirmArmed = false
                confirmDeadline = nil
                confirmSecondsLeft = 0
                add(.system, "Confirmation timed out. Nothing was sent.")
            } else {
                confirmSecondsLeft = left
            }
        }
    }

    // MARK: Input from bands (real or simulated)

    func receive(event: BandEvent) {
        let info = (event.side == .left) ? "Left" : "Right"
        add(.clench, "\(info) band: \(event.count) clench\(event.count == 1 ? "" : "es")")
        if event.side == .left { left.lastEvent = Date() } else { right.lastEvent = Date() }
        handle(fusion.ingest(event, at: now()))
    }

    func receive(status: BandStatus) {
        var info = BandInfo(connection: .connected, status: status, lastEvent: nil)
        if status.side == .left { info.lastEvent = left.lastEvent; left = info }
        else { info.lastEvent = right.lastEvent; right = info }
    }

    func receive(signal: SignalPacket, side: Side) {
        if side == .left { leftSignal.append(signal) } else { rightSignal.append(signal) }
    }

    /// 25 fake samples per 50 ms (500 Hz). A burst of bigger swings follows any fake clench.
    private func feedDemoSignal() {
        demoSeq &+= 1
        let burst = now() < demoBurstUntil
        let amp = burst ? 600.0 : 40.0
        let samples = (0..<25).map { _ in UInt16(2048 + Double.random(in: -amp...amp)) }
        var raw = [UInt8(demoSeq & 0xFF), UInt8(demoSeq >> 8), 25, burst ? 1 : 0]
        for v in samples { raw += [UInt8(v & 0xFF), UInt8(v >> 8)] }
        if let p = SignalPacket(data: Data(raw)) {
            receive(signal: p, side: .left)
            receive(signal: p, side: .right)
        }
    }

    func bandDisconnected(_ side: Side) {
        if side == .left { left.connection = .disconnected } else { right.connection = .disconnected }
        add(.system, "\(side == .left ? "Left" : "Right") band disconnected")
    }

    // MARK: Buttons on the screen

    /// Same as clenching both fists twice.
    func toggleCommandMode() { send(Gesture(.both, 2)) }

    /// Same as clenching both fists once. Freezes speech and mutes the mic right away.
    func togglePause() { send(Gesture(.both, 1)) }

    /// Same as the second "go ahead" clench.
    func confirm() { send(Gesture(.right, 1)) }

    /// Same as the cancel-all clench.
    func cancel() { send(Gesture(.both, 3)) }

    var canPause: Bool { mode != .off }

    private func send(_ g: Gesture) {
        add(.gesture, "Screen button: \(describe(g))")
        apply(machine.handle(g, at: now()))
    }

    // MARK: Demo helpers (no hardware needed)

    func simulate(_ hand: Hand, _ count: Int) {
        demoBurstUntil = now() + 0.5
        switch hand {
        case .left: receive(event: BandEvent(side: .left, count: count, ageMs: 700))
        case .right: receive(event: BandEvent(side: .right, count: count, ageMs: 700))
        case .both:
            receive(event: BandEvent(side: .left, count: count, ageMs: 700))
            receive(event: BandEvent(side: .right, count: count, ageMs: 720))
        }
    }

    /// Pretends Claude just suggested something that sends a message, so you can try confirm-before-send.
    func simulateProposal() {
        proposal = "Send this text to Sam: \"Running ten minutes late.\""
        machine.sensitiveActionPending = true
        confirmArmed = false
        add(.reply, "Claude proposes: \(proposal ?? "")")
        speaker.say("Should I send that text to Sam? Clench go ahead twice to confirm.")
    }

    private func setDemoBands(_ on: Bool) {
        if on {
            for side in [Side.left, Side.right] {
                let raw: [UInt8] = [0, side.rawValue, 0x07, 0xFF, 1, 0x20, 0x03, 0x80, 0x02]
                if let st = BandStatus(data: Data(raw)) { receive(status: st) }
            }
            add(.system, "Demo bands connected (simulated)")
        } else {
            left.connection = .disconnected
            right.connection = .disconnected
        }
    }

    // MARK: Core wiring

    private func handle(_ outputs: [GestureFusion.Output]) {
        for o in outputs {
            switch o {
            case .ambiguous:
                add(.system, "Both hands moved with different counts. Ignored.")
            case .gesture(let g):
                add(.gesture, "Gesture: \(describe(g))")
                apply(machine.handle(g, at: now()))
            }
        }
    }

    private func apply(_ actions: [Action]) {
        for a in actions {
            switch a {
            case .setMode(let m):
                mode = m
                add(.system, "Mode: \(label(m))")
                if m != .command { dropPending() }
            case .earcon(let e):
                if e == .error { NSSound.beep() }
            case .pauseAudio: speaker.pause()
            case .resumeAudio: speaker.resume()
            case .muteMic(let m): add(.system, m ? "Microphone muted" : "Microphone live")
            case .askToConfirm:
                confirmArmed = true
                confirmDeadline = now() + machine.confirmWindow
                confirmSecondsLeft = Int(machine.confirmWindow)
                add(.system, "Waiting for a second go-ahead to confirm")
            case .run(let cmd):
                run(cmd)
            }
        }
    }

    private func run(_ cmd: Command) {
        add(.command, "Command: \(label(cmd))")
        if cmd == .cancelAll { speaker.stop(); dropPending(); }
        if cmd == .goAhead, let p = proposal {
            add(.reply, "Confirmed and sent: \(p)")
            dropPending()
            speaker.say("Sent.")
            return
        }
        thinking = true
        let agent = self.agent
        Task {
            defer { thinking = false }
            do {
                let text = try await agent.reply(to: AgentRequest(command: cmd))
                lastReply = text
                add(.reply, text)
                speaker.say(text)
            } catch {
                add(.error, "Agent error: \(error)")
            }
        }
    }

    private func dropPending() {
        proposal = nil
        confirmArmed = false
        confirmDeadline = nil
        confirmSecondsLeft = 0
        machine.sensitiveActionPending = false
    }

    private func add(_ kind: LogEntry.Kind, _ text: String) {
        log.insert(LogEntry(kind: kind, text: text), at: 0)
        if log.count > 200 { log.removeLast(log.count - 200) }
    }

    // MARK: Plain-language labels

    func label(_ m: Mode) -> String {
        switch m { case .off: return "Off"; case .command: return "Listening"; case .paused: return "Paused" }
    }

    func label(_ c: Command) -> String {
        switch c {
        case .no: return "No"
        case .repeatThat: return "Repeat that"
        case .saveForLater: return "Save for later"
        case .goAhead: return "Go ahead"
        case .takePicture: return "Take a picture"
        case .tellMeMore: return "Tell me more"
        case .cancelAll: return "Cancel everything"
        }
    }

    func describe(_ g: Gesture) -> String {
        let hand: String
        switch g.hand { case .left: hand = "left"; case .right: hand = "right"; case .both: hand = "both hands" }
        return "\(hand) ×\(g.count)"
    }
}
