import SwiftUI

@main
struct SonoraApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(appState)
                .environmentObject(appState.apiKeyStore)
                .environmentObject(appState.customVoiceStore)
                .environmentObject(appState.libraryStore)
                .environmentObject(appState.stylePresetStore)
                .environmentObject(appState.audioPlayer)
                .onOpenURL { url in
                    appState.handleIncomingBackupURL(url)
                }
        }
    }
}
