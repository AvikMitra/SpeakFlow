import SwiftUI
import AVFoundation

struct SettingsView: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var themeManager: ThemeManager
    @AppStorage("defaultFontSize") var defaultFontSize: Double = 18
    @AppStorage("autoScrollEnabled") var autoScrollEnabled: Bool = true
    @AppStorage("keepScreenOn") var keepScreenOn: Bool = false
    @State private var showDeleteAllConfirm = false

    var body: some View {
        NavigationView {
            ZStack {
                themeManager.current.background.ignoresSafeArea()

                List {
                    Section {
                        HStack {
                            Label("Default Font Size", systemImage: "textformat.size")
                                .foregroundColor(themeManager.current.text)
                            Spacer()
                            Stepper("\(Int(defaultFontSize))pt", value: $defaultFontSize, in: 12...32, step: 1)
                                .foregroundColor(themeManager.current.text)
                        }

                        Toggle(isOn: $autoScrollEnabled) {
                            Label("Auto-Scroll Text", systemImage: "scroll")
                                .foregroundColor(themeManager.current.text)
                        }
                        .tint(.speakAccent)

                        Toggle(isOn: $keepScreenOn) {
                            Label("Keep Screen On (Text Mode)", systemImage: "sun.max")
                                .foregroundColor(themeManager.current.text)
                        }
                        .tint(.speakAccent)
                        .onChange(of: keepScreenOn) { _, on in
                            UIApplication.shared.isIdleTimerDisabled = on
                        }

                    } header: {
                        Text("Reading").foregroundColor(themeManager.current.subtext)
                    }
                    .listRowBackground(themeManager.current.surface)

                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Playback Speed", systemImage: "speedometer")
                                .foregroundColor(themeManager.current.text)
                            Text(player.displayRate)
                                .font(.system(.subheadline, design: .monospaced).bold())
                                .foregroundColor(.speakAccent)
                            Slider(
                                value: Binding(
                                    get: { Double(player.speakingRate) },
                                    set: { player.setRate(Float($0)) }
                                ),
                                in: Double(AVSpeechUtteranceMinimumSpeechRate)...Double(AVSpeechUtteranceMaximumSpeechRate)
                            ).accentColor(.speakAccent)
                        }
                        .padding(.vertical, 4)

                        NavigationLink {
                            VoicePickerSheet()
                        } label: {
                            HStack {
                                Label("Voice", systemImage: "waveform")
                                    .foregroundColor(themeManager.current.text)
                                Spacer()
                                Text(player.selectedVoice?.name ?? "Default")
                                    .foregroundColor(themeManager.current.subtext)
                            }
                        }
                    } header: {
                        Text("Audio").foregroundColor(themeManager.current.subtext)
                    }
                    .listRowBackground(themeManager.current.surface)

                    Section {
                        HStack {
                            Label("Documents in Library", systemImage: "books.vertical")
                                .foregroundColor(themeManager.current.text)
                            Spacer()
                            Text("\(library.documents.count)")
                                .foregroundColor(themeManager.current.subtext)
                        }

                        Button(role: .destructive) {
                            showDeleteAllConfirm = true
                        } label: {
                            Label("Clear Library", systemImage: "trash")
                                .foregroundColor(.red)
                        }
                    } header: {
                        Text("Library").foregroundColor(themeManager.current.subtext)
                    }
                    .listRowBackground(themeManager.current.surface)

                    Section {
                        HStack {
                            Label("Version", systemImage: "info.circle")
                                .foregroundColor(themeManager.current.text)
                            Spacer()
                            Text("1.0.0").foregroundColor(themeManager.current.subtext)
                        }
                        Link(destination: URL(string: "https://support.apple.com/en-us/HT204283")!) {
                            Label("Download More Voices", systemImage: "arrow.down.circle")
                                .foregroundColor(.speakAccent)
                        }
                    } header: {
                        Text("About").foregroundColor(themeManager.current.subtext)
                    }
                    .listRowBackground(themeManager.current.surface)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .alert("Clear Library?", isPresented: $showDeleteAllConfirm) {
                Button("Clear All", role: .destructive) {
                    library.documents.forEach { library.removeDocument(id: $0.id) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will remove all documents and their bookmarks. This cannot be undone.")
            }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(themeManager.current.isDark ? .dark : .light)
    }
}
