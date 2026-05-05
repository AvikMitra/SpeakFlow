import SwiftUI

// MARK: - Bookmarks Sheet

struct BookmarksSheet: View {
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var player: AudioPlayerService
    @Environment(\.dismiss) var dismiss
    let doc: ReadingDocument

    var currentDoc: ReadingDocument? { library.documents.first(where: { $0.id == doc.id }) }
    var bookmarks: [ReadingBookmark] { currentDoc?.bookmarks ?? [] }

    var body: some View {
        NavigationView {
            ZStack {
                Color.speakBG.ignoresSafeArea()

                if bookmarks.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 48)).foregroundColor(.speakSubtext)
                        Text("No Bookmarks Yet")
                            .font(.title3.bold()).foregroundColor(.speakText)
                        Text("Tap the bookmark button while reading to save your place.")
                            .foregroundColor(.speakSubtext)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                } else {
                    List {
                        ForEach(bookmarks) { bm in
                            Button {
                                player.seek(to: bm.wordIndex)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Image(systemName: "bookmark.fill")
                                            .foregroundColor(.speakAccent)
                                        Text("Word \(bm.wordIndex + 1)")
                                            .font(.caption.bold())
                                            .foregroundColor(.speakSubtext)
                                        Spacer()
                                        Text(bm.createdAt, style: .date)
                                            .font(.caption2).foregroundColor(.speakSubtext)
                                    }
                                    Text("…\(bm.pageContext)…")
                                        .font(.subheadline)
                                        .foregroundColor(.speakText)
                                        .lineLimit(3)
                                    if !bm.note.isEmpty {
                                        Text(bm.note)
                                            .font(.caption.italic())
                                            .foregroundColor(.speakAccent)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(Color.speakCard)
                        }
                        .onDelete { indexSet in
                            for idx in indexSet {
                                library.removeBookmark(from: doc.id, bookmarkID: bookmarks[idx].id)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Bookmarks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }.foregroundColor(.speakAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Voice Picker Sheet

struct VoicePickerSheet: View {
    @EnvironmentObject var player: AudioPlayerService
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            ZStack {
                Color.speakBG.ignoresSafeArea()

                List {
                    Section {
                        ForEach(player.availableVoices) { voice in
                            Button {
                                player.selectedVoice = voice
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(voice.name)
                                                .font(.subheadline.bold())
                                                .foregroundColor(.speakText)
                                            if voice.isEnhanced {
                                                Text(voice.quality)
                                                    .font(.caption2.bold())
                                                    .foregroundColor(.speakAccent)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.speakAccent.opacity(0.15))
                                                    .clipShape(Capsule())
                                            }
                                        }
                                        Text(voice.language)
                                            .font(.caption).foregroundColor(.speakSubtext)
                                    }
                                    Spacer()
                                    if player.selectedVoice?.id == voice.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(.speakAccent)
                                    }
                                }
                            }
                            .listRowBackground(Color.speakCard)
                        }
                    } header: {
                        Text("English Voices")
                            .foregroundColor(.speakSubtext)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Choose Voice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }.foregroundColor(.speakAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Speed Picker Sheet

struct SpeedPickerSheet: View {
    @EnvironmentObject var player: AudioPlayerService
    @Environment(\.dismiss) var dismiss

    // Rate presets mapped to human-friendly labels
    let presets: [(label: String, rate: Float)] = [
        ("0.5×", AVSpeechUtteranceDefaultSpeechRate * 0.5),
        ("0.75×", AVSpeechUtteranceDefaultSpeechRate * 0.75),
        ("1×", AVSpeechUtteranceDefaultSpeechRate),
        ("1.25×", AVSpeechUtteranceDefaultSpeechRate * 1.25),
        ("1.5×", AVSpeechUtteranceDefaultSpeechRate * 1.5),
        ("1.75×", AVSpeechUtteranceDefaultSpeechRate * 1.75),
        ("2×", AVSpeechUtteranceDefaultSpeechRate * 2.0),
        ("2.5×", AVSpeechUtteranceDefaultSpeechRate * 2.5),
        ("3×", min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * 3.0)),
    ]

    var body: some View {
        NavigationView {
            ZStack {
                Color.speakBG.ignoresSafeArea()

                VStack(spacing: 32) {
                    // Custom fine slider
                    VStack(spacing: 8) {
                        Text("Fine Control")
                            .font(.caption.bold()).foregroundColor(.speakSubtext)
                        Slider(
                            value: Binding(
                                get: { Double(player.speakingRate) },
                                set: { player.setRate(Float($0)) }
                            ),
                            in: Double(AVSpeechUtteranceMinimumSpeechRate)...Double(AVSpeechUtteranceMaximumSpeechRate)
                        )
                        .accentColor(.speakAccent)
                        Text(player.displayRate)
                            .font(.system(.title3, design: .monospaced).bold())
                            .foregroundColor(.speakAccent)
                    }
                    .padding(.horizontal, 28)

                    // Preset buttons
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
                        ForEach(presets, id: \.label) { preset in
                            Button {
                                player.setRate(preset.rate)
                            } label: {
                                Text(preset.label)
                                    .font(.system(.headline, design: .monospaced))
                                    .foregroundColor(isSelected(preset.rate) ? .white : .speakText)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(
                                        isSelected(preset.rate)
                                            ? Color.speakAccent
                                            : Color.speakSurface
                                    )
                                    .cornerRadius(12)
                            }
                        }
                    }
                    .padding(.horizontal, 20)

                    Spacer()
                }
                .padding(.top, 24)
            }
            .navigationTitle("Playback Speed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }.foregroundColor(.speakAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func isSelected(_ rate: Float) -> Bool {
        abs(player.speakingRate - rate) < 0.01
    }
}

import AVFoundation
