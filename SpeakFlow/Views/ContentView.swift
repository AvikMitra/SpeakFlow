import SwiftUI

struct ContentView: View {
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var sleepTimer: SleepTimerService
    @EnvironmentObject var themeManager: ThemeManager
    @State private var selectedTab = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                LibraryView()
                    .tag(0).tabItem { Label("Library", systemImage: "books.vertical.fill") }
                ReaderView()
                    .tag(1).tabItem { Label("Reader", systemImage: "text.word.spacing") }
                SettingsView()
                    .tag(2).tabItem { Label("Settings", systemImage: "gear") }
            }
            .accentColor(.speakAccent)
            .preferredColorScheme(themeManager.current.isDark ? .dark : .light)

            if player.state != .idle && selectedTab != 1 {
                MiniPlayerBar()
                    .padding(.bottom, 55)
                    .onTapGesture { selectedTab = 1 }
            }
        }
        .onReceive(library.$currentDocument) { doc in
            if doc != nil { selectedTab = 1 }
        }
    }
}
