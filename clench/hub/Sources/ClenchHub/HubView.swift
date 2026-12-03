import SwiftUI
import ClenchCore

struct HubView: View {
    @EnvironmentObject var model: HubModel

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                HStack(alignment: .top, spacing: 12) {
                    BandCard(title: "Left band", info: model.left)
                    BandCard(title: "Right band", info: model.right)
                }
                DisclosureGroup("Live signal") {
                    VStack {
                        SignalChartView(title: "Left", buffer: model.leftSignal)
                        SignalChartView(title: "Right", buffer: model.rightSignal)
                    }
                }
                if let p = model.proposal { ConfirmCard(text: p) }
                replyCard
                activityCard
                DemoControls()
            }
            .padding(20)
        }
    }

    // MARK: Header: mode + the two big buttons

    private var header: some View {
        HStack(spacing: 14) {
            Circle().fill(modeColor).frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(modeTitle).font(.title2.bold())
                Text(modeHint).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button(model.mode == .off ? "Turn on" : "Turn off") { model.toggleCommandMode() }
                .controlSize(.large)
            Button(model.mode == .paused ? "Resume" : "Pause") { model.togglePause() }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .tint(model.mode == .paused ? .green : .orange)
                .disabled(!model.canPause)
        }
        .padding(16)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }

    private var modeColor: Color {
        switch model.mode { case .off: return .gray; case .command: return .green; case .paused: return .orange }
    }
    private var modeTitle: String {
        switch model.mode { case .off: return "Off"; case .command: return "Listening for clenches"; case .paused: return "Paused" }
    }
    private var modeHint: String {
        switch model.mode {
        case .off: return "Clench both fists twice to turn on."
        case .command: return "Clench both fists once to pause."
        case .paused: return "Speech is frozen and the mic is muted. Clench both fists once to resume."
        }
    }

    // MARK: Last reply

    private var replyCard: some View {
        Card(title: "Claude said") {
            if model.thinking {
                HStack { ProgressView().controlSize(.small); Text("Thinking…") }
            } else if model.lastReply.isEmpty {
                Text("Nothing yet.").foregroundStyle(.secondary)
            } else {
                Text(model.lastReply).textSelection(.enabled)
            }
        }
    }

    // MARK: Activity

    private var activityCard: some View {
        Card(title: "Recent activity") {
            if model.log.isEmpty {
                Text("Clenches and commands will show up here.").foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.log.prefix(12)) { e in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(e.time, format: .dateTime.hour().minute().second())
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(icon(e.kind))
                            Text(e.text).foregroundStyle(e.kind == .error ? Color.red : Color.primary)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }

    private func icon(_ k: LogEntry.Kind) -> String {
        switch k {
        case .clench: return "✊"
        case .gesture: return "🤝"
        case .command: return "▶️"
        case .reply: return "💬"
        case .system: return "⚙️"
        case .error: return "⚠️"
        }
    }
}

// MARK: - Pieces

struct Card<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct BandCard: View {
    let title: String
    let info: BandInfo

    var body: some View {
        Card(title: title) {
            HStack(spacing: 6) {
                Circle().fill(info.connection == .connected ? Color.green : Color.gray).frame(width: 10, height: 10)
                Text(info.connection == .connected ? "Connected" : "Not connected")
            }
            if let s = info.status, info.connection == .connected {
                Text(s.sensorOK ? "Sensor OK" : "Sensor problem: check the electrodes")
                    .foregroundStyle(s.sensorOK ? Color.secondary : Color.red)
                Text(s.calibrating ? "Calibrating…" : (s.calibrated ? "Calibrated" : "Not calibrated yet"))
                    .foregroundStyle(.secondary)
                Text(s.batteryPercent.map { "Battery \($0)%" } ?? "Battery unknown")
                    .foregroundStyle(.secondary)
            } else {
                Text("Turn the band on and keep it near the Mac.").foregroundStyle(.secondary)
            }
            if let t = info.lastEvent {
                Text("Last clench \(t, style: .relative) ago").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ConfirmCard: View {
    @EnvironmentObject var model: HubModel
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Confirm before sending", systemImage: "exclamationmark.shield")
                .font(.headline)
            Text(text)
            if model.confirmArmed {
                Text("Clench go-ahead once more (or press Confirm) within \(model.confirmSecondsLeft) s to really send it.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Clench go-ahead twice, or press Confirm twice. Nothing is sent until the second one.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button(model.confirmArmed ? "Confirm and send" : "Confirm") { model.confirm() }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .disabled(model.mode != .command)
                Button("Cancel") { model.cancel() }
                    .disabled(model.mode != .command)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.orange.opacity(0.6)))
    }
}

/// Try everything without any hardware.
struct DemoControls: View {
    @EnvironmentObject var model: HubModel

    var body: some View {
        DisclosureGroup("Try it without hardware") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Pretend both bands are connected", isOn: $model.demoBands)
                Text("Fake clenches. Start with Both ×2 to turn on.").font(.caption).foregroundStyle(.secondary)
                ForEach([Hand.left, .right, .both], id: \.self) { hand in
                    HStack {
                        Text(name(hand)).frame(width: 50, alignment: .leading)
                        ForEach(1...3, id: \.self) { n in
                            Button("×\(n)") { model.simulate(hand, n) }
                        }
                    }
                }
                Button("Make Claude propose sending a text") { model.simulateProposal() }
                Divider()
                SecureField("Anthropic API key (optional, kept in memory only)", text: $model.apiKey)
                Text("Agent in use: \(model.agentName)").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 8)
        }
        .padding(14)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
    }

    private func name(_ h: Hand) -> String {
        switch h { case .left: return "Left"; case .right: return "Right"; case .both: return "Both" }
    }
}
