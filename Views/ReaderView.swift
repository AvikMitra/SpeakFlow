import SwiftUI
import AVFoundation

struct ReaderView: View {
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var sleepTimer: SleepTimerService

    @State private var showBookmarks = false
    @State private var showVoicePicker = false
    @State private var showSpeedPicker = false
    @State private var showTimer = false
    @State private var bookmarkNote = ""
    @State private var showNoteInput = false
    @State private var fontSize: CGFloat = 18
    @State private var audioOnlyMode = false

    var document: ReadingDocument? { library.currentDocument }

    var body: some View {
        ZStack {
            Color.speakBG.ignoresSafeArea()

            if let doc = document {
                VStack(spacing: 0) {
                    topBar(doc: doc)

                    if audioOnlyMode {
                        AudioOnlyView(doc: doc)
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView {
                                WordHighlightTextView(
                                    words: doc.words,
                                    currentIndex: player.currentWordIndex,
                                    fontSize: fontSize
                                )
                                .padding(.horizontal, 20)
                                .padding(.vertical, 12)
                                .padding(.bottom, 240)
                            }
                            .onChange(of: player.currentWordIndex) { idx in
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    proxy.scrollTo("word_\(idx)", anchor: .center)
                                }
                                library.updateProgress(docID: doc.id, wordIndex: idx)
                            }
                        }
                    }

                    PlayerControlsPanel(
                        doc: doc,
                        audioOnlyMode: $audioOnlyMode,
                        showVoicePicker: $showVoicePicker,
                        showSpeedPicker: $showSpeedPicker,
                        showBookmarks: $showBookmarks,
                        showTimer: $showTimer,
                        onBookmark: { addBookmark(doc: doc) }
                    )
                }
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "waveform.and.magnifyingglass")
                        .font(.system(size: 60))
                        .foregroundColor(.speakSubtext)
                    Text("No Document Open")
                        .font(.title2.bold()).foregroundColor(.speakText)
                    Text("Go to Library and tap a book to start reading.")
                        .foregroundColor(.speakSubtext)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
            }
        }
        .sheet(isPresented: $showBookmarks) {
            if let doc = document { BookmarksSheet(doc: doc) }
        }
        .sheet(isPresented: $showVoicePicker) {
            VoicePickerSheet()
        }
        .sheet(isPresented: $showSpeedPicker) {
            SpeedPickerSheet()
        }
        .sheet(isPresented: $showTimer) {
            SleepTimerSheet()
        }
        .alert("Add Bookmark Note", isPresented: $showNoteInput) {
            TextField("Optional note…", text: $bookmarkNote)
            Button("Save") {
                if let doc = document {
                    library.addBookmark(to: doc.id, at: player.currentWordIndex, note: bookmarkNote)
                    bookmarkNote = ""
                }
            }
            Button("Cancel", role: .cancel) { bookmarkNote = "" }
        }
    }

    // MARK: - Top Bar

    private func topBar(doc: ReadingDocument) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(doc.title)
                    .font(.system(.headline, design: .rounded)).foregroundColor(.speakText)
                    .lineLimit(1)
                Text(doc.author)
                    .font(.caption).foregroundColor(.speakSubtext)
            }
            Spacer()

            // Timer pill — animates in when timer is active
            if sleepTimer.isActive {
                Button { showTimer = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: sleepTimer.isFadingOut ? "moon.zzz.fill" : "moon.fill")
                            .font(.caption.bold())
                        Text(sleepTimer.displayTime)
                            .font(.system(.caption, design: .monospaced).bold())
                    }
                    .foregroundColor(sleepTimer.isFadingOut ? .red : .speakAccent)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(
                        (sleepTimer.isFadingOut ? Color.red : Color.speakAccent)
                            .opacity(0.15)
                            .cornerRadius(20)
                    )
                }
                .transition(.scale.combined(with: .opacity))
            }

            // Font size controls
            HStack(spacing: 12) {
                Button { fontSize = max(12, fontSize - 2) } label: {
                    Image(systemName: "textformat.size.smaller")
                        .foregroundColor(.speakSubtext)
                }
                Button { fontSize = min(30, fontSize + 2) } label: {
                    Image(systemName: "textformat.size.larger")
                        .foregroundColor(.speakSubtext)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.speakBG.opacity(0.95))
        .animation(.spring(response: 0.3), value: sleepTimer.isActive)
    }

    private func addBookmark(doc: ReadingDocument) {
        showNoteInput = true
    }
}

// MARK: - Word Highlight Text View

struct WordHighlightTextView: View {
    let words: [String]
    let currentIndex: Int
    let fontSize: CGFloat

    var body: some View {
        WordFlowLayout(words: words, currentIndex: currentIndex, fontSize: fontSize)
    }
}

struct WordFlowLayout: View {
    let words: [String]
    let currentIndex: Int
    let fontSize: CGFloat

    private var windowStart: Int { max(0, currentIndex - 120) }
    private var windowEnd: Int { min(words.count - 1, currentIndex + 300) }
    private var windowWords: [String] { Array(words[windowStart...windowEnd]) }

    var body: some View {
        let attributed = buildAttributedString()
        Text(attributed)
            .font(.system(size: fontSize, design: .serif))
            .lineSpacing(8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func buildAttributedString() -> AttributedString {
        var result = AttributedString()
        for (offset, word) in windowWords.enumerated() {
            let globalIdx = windowStart + offset
            var wordAttr = AttributedString(word)

            if globalIdx == currentIndex {
                wordAttr.foregroundColor = UIColor(Color.speakBG)
                wordAttr.backgroundColor = UIColor(Color.speakHighlight)
                wordAttr.font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
            } else if globalIdx < currentIndex {
                wordAttr.foregroundColor = UIColor(Color.speakSubtext)
            } else {
                wordAttr.foregroundColor = UIColor(Color.speakText)
            }

            result += wordAttr
            if offset < windowWords.count - 1 {
                result += AttributedString(" ")
            }
        }
        return result
    }
}

// MARK: - Audio Only Mode

struct AudioOnlyView: View {
    let doc: ReadingDocument
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var sleepTimer: SleepTimerService

    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            WaveformAnimation(isPlaying: player.state == .playing)
                .frame(height: 80)

            VStack(spacing: 8) {
                Text(doc.title)
                    .font(.system(.title2, design: .rounded).bold())
                    .foregroundColor(.speakText)
                    .multilineTextAlignment(.center)
                Text(doc.author)
                    .font(.subheadline).foregroundColor(.speakSubtext)
            }
            .padding(.horizontal, 32)

            Text("Word \(player.currentWordIndex + 1) of \(doc.totalWords)")
                .font(.caption).foregroundColor(.speakSubtext)

            // Compact timer ring shown in audio-only mode
            if sleepTimer.isActive {
                audioModeTimerRing
            }

            Spacer()
        }
    }

    var audioModeTimerRing: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(Color.speakSurface, lineWidth: 6)
                    .frame(width: 80, height: 80)
                Circle()
                    .trim(from: 0, to: CGFloat(1.0 - sleepTimer.progress))
                    .stroke(
                        sleepTimer.isFadingOut ? Color.red : Color.speakAccent,
                        style: StrokeStyle(lineWidth: 6, lineCap: .round)
                    )
                    .frame(width: 80, height: 80)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: sleepTimer.remainingSeconds)
                VStack(spacing: 1) {
                    Image(systemName: "moon.fill")
                        .font(.caption2)
                        .foregroundColor(sleepTimer.isFadingOut ? .red : .speakAccent)
                    Text(sleepTimer.displayTime)
                        .font(.system(.caption, design: .monospaced).bold())
                        .foregroundColor(.speakText)
                }
            }
            Text("Sleep timer")
                .font(.caption2).foregroundColor(.speakSubtext)
        }
        .transition(.scale.combined(with: .opacity))
        .animation(.spring(), value: sleepTimer.isActive)
    }
}

// MARK: - Waveform Animation

struct WaveformAnimation: View {
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<20, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.speakAccent)
                    .frame(width: 4)
                    .frame(height: isPlaying ? barHeight(for: i) : 8)
                    .animation(
                        isPlaying ? .easeInOut(duration: 0.4 + Double(i) * 0.03)
                            .repeatForever(autoreverses: true)
                            .delay(Double(i) * 0.05) : .default,
                        value: isPlaying
                    )
            }
        }
    }

    private func barHeight(for index: Int) -> CGFloat {
        let heights: [CGFloat] = [20, 35, 55, 45, 70, 60, 40, 75, 50, 30, 65, 45, 55, 35, 70, 40, 60, 30, 50, 20]
        return heights[index % heights.count]
    }
}

// MARK: - Player Controls Panel

struct PlayerControlsPanel: View {
    let doc: ReadingDocument
    @Binding var audioOnlyMode: Bool
    @Binding var showVoicePicker: Bool
    @Binding var showSpeedPicker: Bool
    @Binding var showBookmarks: Bool
    @Binding var showTimer: Bool
    let onBookmark: () -> Void

    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var sleepTimer: SleepTimerService

    var body: some View {
        VStack(spacing: 0) {
            Divider().background(Color.speakSurface)

            VStack(spacing: 16) {
                // Progress slider
                VStack(spacing: 4) {
                    Slider(value: Binding(
                        get: { Double(player.currentWordIndex) },
                        set: { player.seek(to: Int($0)) }
                    ), in: 0...Double(max(1, doc.totalWords - 1)))
                    .accentColor(.speakAccent)

                    HStack {
                        Text(timeString(for: player.currentWordIndex))
                        Spacer()
                        Text("-\(timeString(for: doc.totalWords - player.currentWordIndex))")
                    }
                    .font(.caption2).foregroundColor(.speakSubtext)
                }

                // Main transport controls
                HStack(spacing: 28) {
                    Button { showSpeedPicker = true } label: {
                        Text(player.displayRate)
                            .font(.system(.subheadline, design: .monospaced).bold())
                            .foregroundColor(.speakAccent)
                            .frame(width: 48, height: 36)
                            .background(Color.speakSurface.cornerRadius(8))
                    }

                    Button { player.skipBackward(words: 20) } label: {
                        Image(systemName: "gobackward.10")
                            .font(.title2).foregroundColor(.speakText)
                    }

                    Button {
                        if player.state == .playing { player.pause() }
                        else { player.play() }
                    } label: {
                        ZStack {
                            Circle().fill(Color.speakAccent).frame(width: 64, height: 64)
                            Image(systemName: player.state == .playing ? "pause.fill" : "play.fill")
                                .font(.title2).foregroundColor(.white)
                        }
                    }
                    .shadow(color: Color.speakAccent.opacity(0.4), radius: 12)

                    Button { player.skipForward(words: 20) } label: {
                        Image(systemName: "goforward.10")
                            .font(.title2).foregroundColor(.speakText)
                    }

                    Button { showVoicePicker = true } label: {
                        Image(systemName: "waveform")
                            .font(.title2).foregroundColor(.speakSubtext)
                            .frame(width: 48, height: 36)
                    }
                }

                // Secondary controls — bookmark | bookmarks | timer | audio toggle
                HStack(spacing: 0) {
                    Button(action: onBookmark) {
                        VStack(spacing: 3) {
                            Image(systemName: "bookmark.fill")
                            Text("Mark").font(.system(size: 9))
                        }
                        .font(.caption)
                        .foregroundColor(.speakSubtext)
                    }

                    Spacer()

                    Button { showBookmarks = true } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "list.bullet.rectangle")
                            Text("Bookmarks").font(.system(size: 9))
                        }
                        .font(.caption)
                        .foregroundColor(.speakSubtext)
                    }

                    Spacer()

                    // ── Sleep Timer button ──
                    Button { showTimer = true } label: {
                        VStack(spacing: 3) {
                            ZStack {
                                Image(systemName: sleepTimer.isActive
                                      ? (sleepTimer.isFadingOut ? "moon.zzz.fill" : "moon.fill")
                                      : "moon")
                                .font(.caption)
                                .foregroundColor(
                                    sleepTimer.isFadingOut ? .red :
                                    sleepTimer.isActive ? .speakAccent : .speakSubtext
                                )
                            }
                            Text(sleepTimer.isActive ? sleepTimer.displayTime : "Timer")
                                .font(.system(size: 9, design: sleepTimer.isActive ? .monospaced : .default))
                                .foregroundColor(
                                    sleepTimer.isFadingOut ? .red :
                                    sleepTimer.isActive ? .speakAccent : .speakSubtext
                                )
                        }
                        // Outer indicator ring when active
                        .padding(6)
                        .background(
                            sleepTimer.isActive
                                ? (sleepTimer.isFadingOut ? Color.red : Color.speakAccent).opacity(0.12)
                                : Color.clear
                        )
                        .cornerRadius(8)
                        .scaleEffect(sleepTimer.isFadingOut ? 1.08 : 1.0)
                        .animation(
                            sleepTimer.isFadingOut
                                ? .easeInOut(duration: 0.65).repeatForever(autoreverses: true)
                                : .default,
                            value: sleepTimer.isFadingOut
                        )
                    }

                    Spacer()

                    Button {
                        withAnimation(.spring()) { audioOnlyMode.toggle() }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: audioOnlyMode ? "text.alignleft" : "headphones")
                            Text(audioOnlyMode ? "Text" : "Audio").font(.system(size: 9))
                        }
                        .font(.caption)
                        .foregroundColor(audioOnlyMode ? .speakAccent : .speakSubtext)
                    }
                }
                .padding(.horizontal, 8)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(
                Color.speakCard
                    .shadow(color: .black.opacity(0.4), radius: 20, y: -10)
                    .ignoresSafeArea(edges: .bottom)
            )
        }
    }

    private func timeString(for wordIndex: Int) -> String {
        let seconds = wordIndex * 60 / max(1, 180)
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%d:%02d", m, s)
    }
}

// MARK: - Mini Player Bar

struct MiniPlayerBar: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var sleepTimer: SleepTimerService

    var body: some View {
        HStack(spacing: 16) {
            if let doc = library.currentDocument {
                Image(systemName: doc.type.icon)
                    .foregroundColor(doc.type.color)
                    .frame(width: 36, height: 36)
                    .background(Color.speakSurface.cornerRadius(8))

                VStack(alignment: .leading, spacing: 2) {
                    Text(doc.title)
                        .font(.caption.bold()).foregroundColor(.speakText).lineLimit(1)
                    HStack(spacing: 6) {
                        Text("Word \(player.currentWordIndex + 1)")
                            .font(.caption2).foregroundColor(.speakSubtext)
                        if sleepTimer.isActive {
                            Text("·").foregroundColor(.speakSubtext).font(.caption2)
                            Image(systemName: "moon.fill").font(.caption2)
                                .foregroundColor(sleepTimer.isFadingOut ? .red : .speakAccent)
                            Text(sleepTimer.displayTime)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundColor(sleepTimer.isFadingOut ? .red : .speakAccent)
                        }
                    }
                }
                Spacer()
            }

            Button {
                if player.state == .playing { player.pause() } else { player.play() }
            } label: {
                Image(systemName: player.state == .playing ? "pause.fill" : "play.fill")
                    .font(.title3).foregroundColor(.speakAccent)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color.speakCard.cornerRadius(16).shadow(color: .black.opacity(0.3), radius: 10))
        .padding(.horizontal, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
