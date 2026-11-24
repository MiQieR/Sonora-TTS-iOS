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

            // 仅在离开详情播放器、不在合成页且未处于语音库多选模式时展示迷你播放条
            if appState.shouldShowMiniPlayer {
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
