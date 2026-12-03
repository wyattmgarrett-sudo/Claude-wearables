import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var assistant: Assistant
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var neckband: NeckbandBLE
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("sk-ant-…", text: $settings.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Anthropic API key")
                } footer: {
                    Text("Create one at platform.claude.com under API Keys. It's stored in your iPhone's Keychain.")
                }

                Section("Claude") {
                    TextField("Model", text: $settings.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Effort", selection: $settings.effort) {
                        ForEach(AppSettings.efforts, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                    Text("Low effort gives the fastest spoken replies. Raise it for harder questions.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Hardware tests") {
                    Button("📷 Camera test: take a photo") { assistant.testCamera() }
                    Button("🎙 Mic test: play back my last recording") { assistant.playLastRecording() }
                    Button("🔊 Speaker test: say something") { assistant.testSpeaker() }
                    if let photo = assistant.lastPhoto {
                        Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 200)
                    }
                    Text("Mic test: hold the talk button, say something, let go, then tap play back.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Neckband (Bluetooth)") {
                    LabeledContent("Status", value: neckband.state.rawValue)
                    if let name = neckband.deviceName { LabeledContent("Device", value: name) }
                    LabeledContent("MTU", value: neckband.mtu > 0 ? "\(neckband.mtu) bytes" : "–")
                    LabeledContent("Camera", value: neckband.cameraOK ? "OK" : "–")
                    LabeledContent("Mic", value: neckband.micOK ? "OK" : "–")
                    LabeledContent("Battery", value: neckband.battery.map { "\($0)%" } ?? "not measured yet")
                    LabeledContent("Audio packets", value: "\(neckband.audioPackets) (dropped \(neckband.droppedAudioPackets))")
                    if let info = neckband.lastPhotoInfo { LabeledContent("Last photo", value: info) }
                    Picker("Photo size", selection: $settings.neckbandPhotoSize) {
                        ForEach(0..<NeckbandProtocol.photoSizes.count, id: \.self) {
                            Text(NeckbandProtocol.photoSizes[$0]).tag($0)
                        }
                    }
                    HStack {
                        Button("Connect") { neckband.connect() }
                        Spacer()
                        Button("Ping") { neckband.ping() }
                        Spacer()
                        Button("Disconnect", role: .destructive) { neckband.disconnect() }
                    }
                    .buttonStyle(.borderless)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
