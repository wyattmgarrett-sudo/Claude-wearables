import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject var assistant: Assistant
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var neckband: NeckbandBLE
    @EnvironmentObject var transcriber: Transcriber
    @State private var showSettings = false
    @State private var typed = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                header
                conversation
                if assistant.phase == .listening, !transcriber.partial.isEmpty {
                    Text(transcriber.partial)
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                typedInput
                talkButtons
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .navigationTitle("Neckband")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("New") { assistant.newConversation() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(assistant)
                    .environmentObject(settings)
                    .environmentObject(neckband)
            }
            .onAppear {
                if settings.apiKey.isEmpty { showSettings = true }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Picker("Source", selection: $settings.source) {
                ForEach(InputSource.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: settings.source) { _, newValue in
                assistant.stopEverything()
                if newValue == .neckband { neckband.connect() } else { neckband.disconnect() }
            }

            HStack {
                Circle().fill(phaseColor).frame(width: 10, height: 10)
                Text(assistant.phase.rawValue).font(.subheadline.weight(.medium))
                Spacer()
                if settings.source == .neckband {
                    Text(neckband.state.rawValue).font(.caption).foregroundStyle(.secondary)
                    if neckband.state == .idle || neckband.state == .bluetoothOff {
                        Button("Connect") { neckband.connect() }.font(.caption)
                    }
                }
            }
        }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if assistant.log.isEmpty {
                        Text("Hold the mic button and ask anything. Hold the eye button to ask about what's in front of you.")
                            .foregroundStyle(.secondary).padding(.top, 40)
                    }
                    ForEach(assistant.log) { entry in
                        LogRow(entry: entry).id(entry.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: assistant.log.count) { _, _ in
                if let last = assistant.log.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
        }
    }

    private var typedInput: some View {
        HStack {
            TextField("Or type a question", text: $typed)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.send)
                .onSubmit { assistant.send(text: typed, withPhoto: false); typed = "" }
            Button {
                assistant.send(text: typed, withPhoto: true); typed = ""
            } label: { Image(systemName: "eye") }
            .disabled(typed.isEmpty)
        }
    }

    private var talkButtons: some View {
        HStack(spacing: 24) {
            HoldButton(systemImage: "mic.fill", label: "Hold to talk",
                       active: assistant.phase == .listening) {
                assistant.startListening()
            } onRelease: {
                assistant.finishListening(withPhoto: false)
            }
            HoldButton(systemImage: "eye.fill", label: "Look + ask",
                       active: false) {
                assistant.startListening()
            } onRelease: {
                assistant.finishListening(withPhoto: true)
            }
            Button {
                assistant.stopEverything()
            } label: {
                VStack {
                    Image(systemName: "stop.fill").font(.title2)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Color.secondary.opacity(0.2)))
                    Text("Stop").font(.caption2)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var phaseColor: Color {
        switch assistant.phase {
        case .idle: return .gray
        case .listening: return .red
        case .thinking: return .orange
        case .speaking: return .green
        }
    }
}

struct LogRow: View {
    let entry: LogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if !entry.text.isEmpty { Text(entry.text).textSelection(.enabled) }
            if let image = entry.image {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxHeight: 180).clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(background))
    }

    private var title: String {
        switch entry.role {
        case .you: return "You"
        case .claude: return "Claude"
        case .system: return "System"
        }
    }

    private var background: Color {
        switch entry.role {
        case .you: return Color.accentColor.opacity(0.12)
        case .claude: return Color.secondary.opacity(0.1)
        case .system: return Color.yellow.opacity(0.12)
        }
    }
}

/// Press-and-hold button: fires onPress when touched, onRelease when let go.
struct HoldButton: View {
    let systemImage: String
    let label: String
    let active: Bool
    let onPress: () -> Void
    let onRelease: () -> Void
    @State private var pressing = false

    var body: some View {
        VStack {
            Image(systemName: systemImage).font(.title)
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(Circle().fill(pressing || active ? Color.red : Color.accentColor))
                .scaleEffect(pressing ? 1.1 : 1)
                .animation(.easeOut(duration: 0.15), value: pressing)
            Text(label).font(.caption2)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !pressing {
                        pressing = true
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        onPress()
                    }
                }
                .onEnded { _ in
                    pressing = false
                    onRelease()
                }
        )
        .accessibilityLabel(label)
    }
}
