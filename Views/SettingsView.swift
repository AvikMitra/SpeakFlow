import SwiftUI
import AVFoundation

struct SettingsView: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: DocumentLibrary
    @AppStorage("defaultFontSize") var defaultFontSize: Double = 18
    @AppStorage("autoScrollEnabled") var autoScrollEnabled: Bool = true
    @AppStorage("keepScreenOn") var keepScreenOn: Bool = false
    @State private var showDeleteAllConfirm = false

    var body: some View {
        NavigationView {
            ZStack {
                Color.speakBG.ignoresSafeArea()

                List {
                    Section {
                        HStack {
                            Label("Default Font Size", systemImage: "textformat.size")
                                .foregroundColor(.speakText)
                            Spacer()
                            Stepper("\(Int(defaultFontSize))pt", value: $defaultFontSize, in: 12...32, step: 1)
                                .foregroundColor(.speakText)
                        }

                        Toggle(isOn: $autoScrollEnabled) {
                            Label("Auto-Scroll Text", systemImage: "scroll")
                                .foregroundColor(.speakText)
                        }
                        .tint(.speakAccent)

                        Toggle(isOn: $keepScreenOn) {
                            Label("Keep Screen On (Text Mode)", systemImage: "sun.max")
                                .foregroundColor(.speakText)
                        }
                        .tint(.speakAccent)
                        .onChange(of: keepScreenOn) { on in
                            UIApplication.shared.isIdleTimerDisabled = on
                        }

                    } header: {
                        Text("Reading").foregroundColor(.speakSubtext)
                    }
                    .listRowBackground(Color.speakCard)

                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Playback Speed", systemImage: "speedometer")
                                .foregroundColor(.speakText)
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
                                    .foregroundColor(.speakText)
                                Spacer()
                                Text(player.selectedVoice?.name ?? "Default")
                                    .foregroundColor(.speakSubtext)
                            }
                        }
                    } header: {
                        Text("Audio").foregroundColor(.speakSubtext)
                    }
                    .listRowBackground(Color.speakCard)

                    Section {
                        HStack {
                            Label("Documents in Library", systemImage: "books.vertical")
                                .foregroundColor(.speakText)
                            Spacer()
                            Text("\(library.documents.count)")
                                .foregroundColor(.speakSubtext)
                        }

                        Button(role: .destructive) {
                            showDeleteAllConfirm = true
                        } label: {
                            Label("Clear Library", systemImage: "trash")
                                .foregroundColor(.red)
                        }
                    } header: {
                        Text("Library").foregroundColor(.speakSubtext)
                    }
                    .listRowBackground(Color.speakCard)

                    Section {
                        HStack {
                            Label("Version", systemImage: "info.circle")
                                .foregroundColor(.speakText)
                            Spacer()
                            Text("1.0.0").foregroundColor(.speakSubtext)
                        }
                        Link(destination: URL(string: "https://support.apple.com/en-us/HT204283")!) {
                            Label("Download More Voices", systemImage: "arrow.down.circle")
                                .foregroundColor(.speakAccent)
                        }
                    } header: {
                        Text("About").foregroundColor(.speakSubtext)
                    }
                    .listRowBackground(Color.speakCard)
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
        .preferredColorScheme(.dark)
    }
}
