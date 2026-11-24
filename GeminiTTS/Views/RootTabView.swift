import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var audioPlayer: AudioPlayerManager

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $appState.selectedTab) {
                SynthesizeView()
                    .tabItem {
                        Label("合成", systemImage: "waveform")
                    }
                    .tag(AppTab.synthesize)

                LibraryView()
                    .tabItem {
                        Label("语音库", systemImage: "music.note.list")
                    }
                    .tag(AppTab.library)

                SettingsView()
                    .tabItem {
                        Label("设置", systemImage: "slider.horizontal.3")
                    }
                    .tag(AppTab.settings)
            }
            .tint(DS.ColorToken.accent)

            // 语音库正在播放且未处于多选模式时，在非合成页的 Tab 上方停靠迷你播放条
            if appState.selectedTab != .synthesize && !(appState.selectedTab == .library && appState.isLibrarySelecting) {
                MiniPlayerBar()
                    .padding(.bottom, 56)
            }
        }
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .overlay(alignment: .top) {
            if let toast = appState.toast {
                DSToastBanner(toast: toast)
                    .padding(.top, DS.Space.sm)
                    .padding(.horizontal, DS.Space.lg)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(item: $appState.activeExportPayload) { payload in
            ShareSheet(activityItems: payload.fileURLs)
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
            .preferredColorScheme(appState.appearanceMode.colorScheme)
        }
    }
}
