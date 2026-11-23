import SwiftUI

@main
struct GeminiTTSApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(appState)
                .environmentObject(appState.apiKeyStore)
                .environmentObject(appState.libraryStore)
                .environmentObject(appState.stylePresetStore)
                .environmentObject(appState.audioPlayer)
        }
    }
}
