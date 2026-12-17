import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        let palette = appState.appTheme.palette
        TabView(selection: $appState.selectedTab) {
            SynthesizeView()
                .tabItem { Label("工作台", systemImage: "waveform") }
                .tag(AppTab.synthesize)
            VoicesHubView()
                .tabItem { Label("音色", systemImage: "person.wave.2.fill") }
                .tag(AppTab.voices)
            LibraryView()
                .tabItem { Label("语音库", systemImage: "music.note.list") }
                .tag(AppTab.library)
            SettingsView()
                .tabItem { Label("设置", systemImage: "slider.horizontal.3") }
                .tag(AppTab.settings)
        }
        .tint(palette.accent)
        .environment(\.appTheme, appState.appTheme)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .overlay(alignment: .top) {
            if let toast = appState.toast {
                DSToastBanner(toast: toast)
                    .environment(\.appTheme, appState.appTheme)
                    .padding(.top, DS.Space.sm)
                    .padding(.horizontal, DS.Space.lg)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(item: Binding(
            get: { appState.playerSheetItem == nil ? appState.activeExportPayload : nil },
            set: { if appState.playerSheetItem == nil { appState.activeExportPayload = $0 } }
        )) { payload in
            ShareSheet(payload: payload)
        }
        .sheet(item: $appState.playerSheetItem) { item in
            NavigationStack {
                AudioPlayerDetailView(item: item)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("关闭") {
                                appState.playerSheetItem = nil
                            }
                        }
                    }
            }
            .tint(palette.accent)
            .environment(\.appTheme, appState.appTheme)
            .sheet(item: $appState.activeExportPayload) { payload in
                ShareSheet(payload: payload)
            }
            .preferredColorScheme(appState.appearanceMode.colorScheme)
        }
    }
}
