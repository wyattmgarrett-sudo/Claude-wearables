import SwiftUI

@main
struct NeckbandAssistantApp: App {
    @StateObject private var assistant = Assistant()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(assistant)
                .environmentObject(assistant.settings)
                .environmentObject(assistant.neckband)
                .environmentObject(assistant.transcriber)
        }
    }
}
