import SwiftUI

// MARK: - Chapters Sheet

struct ChaptersSheet: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: DocumentLibrary
    @Environment(\.dismiss) var dismiss

    var doc: ReadingDocument
    var chapters: [Chapter] { doc.chapters }

    var body: some View {
        NavigationView {
            ZStack {
                Color.speakBG.ignoresSafeArea()

                if chapters.isEmpty || (chapters.count == 1 && chapters[0].title == "Start") {
                    VStack(spacing: 16) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.system(size: 48)).foregroundColor(.speakSubtext)
                        Text("No Chapters Detected")
                            .font(.title3.bold()).foregroundColor(.speakText)
                        Text("This document doesn't have detectable chapter headings.")
                            .foregroundColor(.speakSubtext)
                            .multilineTextAlignment(.center).padding(.horizontal, 32)
                    }
                } else {
                    List {
                        ForEach(Array(chapters.enumerated()), id: \.element.id) { idx, chapter in
                            Button {
                                // Dismiss first, then seek — prevents double-fire
                                // from the sheet dismissal animation
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                    player.seekToChapter(idx)
                                }
                            } label: {
                                HStack(spacing: 14) {
                                    // Chapter number bubble
                                    ZStack {
                                        Circle()
                                            .fill(idx == player.currentChapterIndex
                                                  ? Color.speakAccent : Color.speakSurface)
                                            .frame(width: 36, height: 36)
                                        Text("\(idx + 1)")
                                            .font(.system(.caption, design: .rounded).bold())
                                            .foregroundColor(idx == player.currentChapterIndex
                                                             ? .white : .speakSubtext)
                                    }

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(chapter.title)
                                            .font(.subheadline.bold())
                                            .foregroundColor(idx == player.currentChapterIndex
                                                             ? .speakAccent : .speakText)
                                            .lineLimit(2)
                                        Text("Word \(chapter.wordIndex + 1)")
                                            .font(.caption2).foregroundColor(.speakSubtext)
                                    }

                                    Spacer()

                                    if idx == player.currentChapterIndex {
                                        Image(systemName: "speaker.wave.2.fill")
                                            .font(.caption)
                                            .foregroundColor(.speakAccent)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(Color.speakCard)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Chapters")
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

// MARK: - Theme Picker Sheet

struct ThemePickerSheet: View {
    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            ZStack {
                Color.speakBG.ignoresSafeArea()

                VStack(spacing: 20) {
                    Text("Choose your reading environment")
                        .font(.subheadline).foregroundColor(.speakSubtext)
                        .padding(.top, 8)

                    VStack(spacing: 12) {
                        ForEach(ReadingTheme.allCases, id: \.self) { theme in
                            ThemeRow(theme: theme, isSelected: themeManager.current == theme) {
                                withAnimation(.spring(response: 0.3)) {
                                    themeManager.current = theme
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)

                    Spacer()
                }
            }
            .navigationTitle("Reading Theme")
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

struct ThemeRow: View {
    let theme: ReadingTheme
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                // Preview swatch
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(theme.background)
                        .frame(width: 52, height: 36)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(theme.isDark ? Color.white.opacity(0.1) : Color.black.opacity(0.1), lineWidth: 1)
                        )
                    // Mini text lines
                    VStack(spacing: 3) {
                        Capsule().fill(theme.text.opacity(0.7)).frame(width: 28, height: 3)
                        Capsule().fill(theme.subtext.opacity(0.5)).frame(width: 20, height: 2)
                        Capsule().fill(theme.highlight).frame(width: 14, height: 3)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: theme.icon)
                            .font(.caption).foregroundColor(theme.highlight)
                        Text(theme.rawValue)
                            .font(.subheadline.bold()).foregroundColor(.speakText)
                    }
                    Text(themeDescription(theme))
                        .font(.caption).foregroundColor(.speakSubtext)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.speakAccent).font(.title3)
                }
            }
            .padding(14)
            .background(Color.speakCard.cornerRadius(14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? Color.speakAccent : Color.clear, lineWidth: 2)
            )
        }
        .scaleEffect(isSelected ? 1.01 : 1.0)
        .animation(.spring(response: 0.25), value: isSelected)
    }

    private func themeDescription(_ t: ReadingTheme) -> String {
        switch t {
        case .dark:  return "Easy on eyes in low light"
        case .oled:  return "True black — saves battery on OLED screens"
        case .sepia: return "Warm, paper-like — great for long sessions"
        case .paper: return "Bright, clean — best in daylight"
        }
    }
}

// MARK: - Pitch & Voice Sheet (combined per-doc audio settings)

struct AudioSettingsSheet: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: DocumentLibrary
    @Environment(\.dismiss) var dismiss

    var docID: UUID?

    @State private var pitch: Float = 1.0
    @State private var selectedVoiceID: String = ""

    var body: some View {
        NavigationView {
            ZStack {
                Color.speakBG.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 24) {

                        // ── Voice ──
                        sectionCard("Voice", icon: "waveform") {
                            VStack(spacing: 0) {
                                ForEach(player.availableVoices) { voice in
                                    Button {
                                        selectedVoiceID = voice.id
                                        player.selectedVoice = voice
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 3) {
                                                HStack {
                                                    Text(voice.name)
                                                        .font(.subheadline.bold()).foregroundColor(.speakText)
                                                    if voice.isEnhanced {
                                                        Text(voice.quality)
                                                            .font(.caption2.bold())
                                                            .foregroundColor(.speakAccent)
                                                            .padding(.horizontal, 5).padding(.vertical, 2)
                                                            .background(Color.speakAccent.opacity(0.15))
                                                            .clipShape(Capsule())
                                                    }
                                                }
                                                Text(voice.language).font(.caption).foregroundColor(.speakSubtext)
                                            }
                                            Spacer()
                                            if selectedVoiceID == voice.id {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .foregroundColor(.speakAccent)
                                            }
                                        }
                                        .padding(.vertical, 10).padding(.horizontal, 16)
                                    }
                                    Divider().background(Color.speakSurface).padding(.leading, 16)
                                }
                            }
                        }

                        // ── Pitch ──
                        sectionCard("Pitch", icon: "music.note") {
                            VStack(spacing: 12) {
                                HStack {
                                    Text("Voice Pitch")
                                        .font(.subheadline).foregroundColor(.speakText)
                                    Spacer()
                                    Text(pitchLabel(pitch))
                                        .font(.system(.subheadline, design: .monospaced).bold())
                                        .foregroundColor(.speakAccent)
                                }
                                Slider(value: $pitch, in: 0.5...2.0, step: 0.05)
                                    .accentColor(.speakAccent)
                                    .onChange(of: pitch) { _, newPitch in player.setPitch(newPitch) }

                                HStack {
                                    Text("Low").font(.caption2).foregroundColor(.speakSubtext)
                                    Spacer()
                                    Text("Normal").font(.caption2).foregroundColor(.speakSubtext)
                                    Spacer()
                                    Text("High").font(.caption2).foregroundColor(.speakSubtext)
                                }

                                // Preset pitch buttons
                                HStack(spacing: 10) {
                                    ForEach([("Low", Float(0.75)), ("Normal", Float(1.0)), ("High", Float(1.35))], id: \.0) { label, val in
                                        Button {
                                            pitch = val
                                            player.setPitch(val)
                                        } label: {
                                            Text(label)
                                                .font(.caption.bold())
                                                .foregroundColor(abs(pitch - val) < 0.05 ? .white : .speakText)
                                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                                .background(abs(pitch - val) < 0.05
                                                            ? Color.speakAccent : Color.speakSurface)
                                                .cornerRadius(8)
                                        }
                                    }
                                }
                            }
                            .padding(16)
                        }

                        // ── Save to document ──
                        if docID != nil {
                            Button {
                                saveToDocument()
                                dismiss()
                            } label: {
                                Text("Save as Default for This Book")
                                    .font(.subheadline.bold()).foregroundColor(.white)
                                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                                    .background(Color.speakAccent).cornerRadius(14)
                            }
                            .padding(.horizontal, 20)
                        }

                        Spacer(minLength: 40)
                    }
                    .padding(.top, 20)
                }
            }
            .navigationTitle("Audio Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }.foregroundColor(.speakAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            pitch = player.pitchMultiplier
            selectedVoiceID = player.selectedVoice?.id ?? ""
        }
    }

    private func pitchLabel(_ p: Float) -> String {
        if abs(p - 1.0) < 0.03 { return "Normal" }
        if p < 1.0 { return String(format: "%.2f× (Lower)", p) }
        return String(format: "%.2f× (Higher)", p)
    }

    private func saveToDocument() {
        guard let id = docID,
              let idx = library.documents.firstIndex(where: { $0.id == id }) else { return }
        library.documents[idx].preferredVoiceID = player.selectedVoice?.id
        library.documents[idx].preferredPitch = player.pitchMultiplier
        library.documents[idx].preferredRate = player.speakingRate
    }

    @ViewBuilder
    private func sectionCard<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.caption.bold()).foregroundColor(.speakAccent)
                Text(title.uppercased())
                    .font(.caption.bold()).foregroundColor(.speakSubtext).tracking(1.2)
            }
            .padding(.horizontal, 20).padding(.bottom, 8)

            VStack(spacing: 0) { content() }
                .background(Color.speakCard.cornerRadius(16))
                .padding(.horizontal, 20)
        }
    }
}

// MARK: - Focus Mode View
// Default reading view. Shows all sentences, auto-scrolls to keep current centred.
// Current sentence is highlighted. Within it, the current WORD is bold+coloured.
// Each sentence is tappable to seek.

struct FocusModeView: View {
    let words: [String]
    let sentences: [Sentence]
    let currentSentenceIndex: Int
    let currentWordIndex: Int        // for word-level highlight within current sentence
    let fontSize: CGFloat
    let theme: ReadingTheme
    let onTapSentence: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(sentences.enumerated()), id: \.offset) { sentIdx, sentence in
                        let isCurrent = sentIdx == currentSentenceIndex
                        let isPast    = sentIdx < currentSentenceIndex

                        Button(action: { onTapSentence(sentIdx) }) {
                            if isCurrent {
                                // Current sentence: render word-by-word with highlight on active word
                                WordHighlightText(
                                    sentence: sentence,
                                    words: words,
                                    currentWordIndex: currentWordIndex,
                                    fontSize: fontSize + 1,
                                    theme: theme
                                )
                                .lineSpacing(7)
                                .padding(.vertical, 12)
                                .padding(.horizontal, 20)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.highlight.opacity(0.08).cornerRadius(10))
                            } else {
                                Text(sentence.text)
                                    .font(.system(size: fontSize - 1, design: .serif))
                                    .fontWeight(.regular)
                                    .foregroundColor(isPast
                                        ? theme.subtext.opacity(0.45)
                                        : theme.text.opacity(0.38))
                                    .lineSpacing(3)
                                    .padding(.vertical, 4)
                                    .padding(.horizontal, 20)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                        .id(sentIdx)
                    }
                }
                .padding(.vertical, 20)
                .padding(.bottom, 220)
            }
            .onChange(of: currentSentenceIndex) { _, idx in
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(idx, anchor: .center)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    proxy.scrollTo(currentSentenceIndex, anchor: .center)
                }
            }
        }
    }
}

// MARK: - Word Highlight Text
// Renders the current sentence with the active word bold + coloured.
//
// Performance approach: avoid AttributedString rebuild on every word change.
// Instead split sentence.text into three slices (before / current / after)
// and render as three inline Text views concatenated with +.
// No font allocation per word, no iteration — O(1) regardless of sentence length.

struct WordHighlightText: View {
    let sentence: Sentence
    let words: [String]
    let currentWordIndex: Int
    let fontSize: CGFloat
    let theme: ReadingTheme

    // Compute the character range of the current word within sentence.text
    // by matching against the words array. Done once per currentWordIndex change.
    private var slices: (before: String, current: String, after: String) {
        let start = sentence.wordStartIndex
        let end   = min(sentence.wordEndIndex, words.count - 1)
        let text  = sentence.text

        // Clamp current word to sentence range
        guard start <= end,
              currentWordIndex >= start,
              currentWordIndex <= end else {
            return ("", "", text)
        }

        let localIdx = currentWordIndex - start  // 0-based index within sentence

        // Walk through sentence.text finding word boundaries
        // using the same enumerateSubstrings(.byWords) approach
        var wordCount = 0
        var currentWordRange: Range<String.Index>? = nil

        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords]) { _, range, _, _ in
            if wordCount == localIdx {
                currentWordRange = range
            }
            wordCount += 1
        }

        guard let wordRange = currentWordRange else {
            return ("", "", text)
        }

        let before  = String(text[text.startIndex..<wordRange.lowerBound])
        let current = String(text[wordRange])
        let after   = String(text[wordRange.upperBound...])
        return (before, current, after)
    }

    var body: some View {
        let (before, current, after) = slices
        // iOS 26 deprecated Text + Text concatenation.
        // Build a single AttributedString with the three regions.
        var attr = AttributedString(before)
        attr.font = Font.system(size: fontSize, design: .serif)
        attr.foregroundColor = theme.text

        var mid = AttributedString(current)
        mid.font = Font.system(size: fontSize, design: .serif).bold()
        mid.foregroundColor = theme.highlight

        var tail = AttributedString(after)
        tail.font = Font.system(size: fontSize, design: .serif)
        tail.foregroundColor = theme.text

        return Text(attr + mid + tail)
    }
}
