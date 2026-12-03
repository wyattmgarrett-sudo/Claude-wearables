import SwiftUI
import AppKit

@main
struct ClenchHubApp: App {
    @StateObject private var model = HubModel()

    init() {
        // Lets `swift run` show a normal window with a Dock icon.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("Clench Hub") {
            HubView()
                .environmentObject(model)
                .frame(minWidth: 520, minHeight: 640)
                .onAppear { model.start() }
        }
    }
}
