import SwiftUI
import AVFoundation

// MARK: - Reader View

struct ReaderView: View {
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var sleepTimer: SleepTimerService
    @EnvironmentObject var themeManager: ThemeManager

    @State private var showBookmarks     = false
    @State private var showVoicePicker   = false
    @State private var showSpeedPicker   = false
    @State private var showTimer         = false
    @State private var showChapters      = false
    @State private var showThemePicker   = false
    @State private var showAudioSettings = false
    @State private var bookmarkNote      = ""
    @State private var showNoteInput     = false
    @State private var fontSize: CGFloat = 18
    @State private var audioOnlyMode     = false
    @State private var focusMode         = false
    @State private var autoScroll        = true
    // Used to force WordReaderView to re-scroll after mode switch
    @State private var scrollTrigger: Int = 0

    var document: ReadingDocument? { library.currentDocument }
    var theme: ReadingTheme { themeManager.current }

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()

            if let doc = document {
                VStack(spacing: 0) {
                    topBar(doc: doc)

                    if audioOnlyMode {
                        AudioOnlyView(doc: doc)
                    } else if focusMode && !doc.sentences.isEmpty {
                        FocusModeView(
                            words: doc.words,
                            sentences: doc.sentences,
                            currentSentenceIndex: player.currentSentenceIndex,
                            fontSize: fontSize,
                            theme: theme,
                            onTapSentence: { player.seekToSentence($0) }
                        )
                    } else {
                        WordReaderView(
                            words: doc.words,
                            currentIndex: player.currentWordIndex,
                            fontSize: fontSize,
                            theme: theme,
                            autoScroll: autoScroll,
                            scrollTrigger: scrollTrigger,
                            onWordTapped: { index in
                                let sentIdx = doc.sentences.firstIndex(where: {
                                    index >= $0.wordStartIndex && index <= $0.wordEndIndex
                                }) ?? doc.sentences.firstIndex(where: {
                                    $0.wordStartIndex >= index
                                }) ?? 0
                                print("👆 wordTapped word=\(index) -> sentIdx=\(sentIdx)")
                                player.seekToSentence(sentIdx)
                                if player.state != .playing { player.play() }
                                library.updateProgress(docID: doc.id, wordIndex: index)
                            }
                        )
                        .id("wordReader_\(focusMode)") // force full rebuild on mode switch
                    }

                    PlayerControlsPanel(
                        doc: doc,
                        audioOnlyMode:     $audioOnlyMode,
                        focusMode:         $focusMode,
                        showVoicePicker:   $showVoicePicker,
                        showSpeedPicker:   $showSpeedPicker,
                        showBookmarks:     $showBookmarks,
                        showTimer:         $showTimer,
                        showChapters:      $showChapters,
                        showThemePicker:   $showThemePicker,
                        showAudioSettings: $showAudioSettings,
                        autoScroll:        $autoScroll,
                        theme:             theme,
                        onBookmark:        { addBookmark(doc: doc) },
                        onFocusToggle: {
                            focusMode.toggle()
                            // After switching to non-focus, trigger a scroll
                            // to the correct position with a slight delay
                            if !focusMode {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    scrollTrigger += 1
                                }
                            }
                        }
                    )
                }
                .onChange(of: player.currentWordIndex) { _, idx in
                    library.updateProgress(docID: doc.id, wordIndex: idx)
                    WidgetSharedData.save(
                        title: doc.title, author: doc.author,
                        progress: Double(idx) / Double(max(1, doc.totalWords)),
                        wordIndex: idx, totalWords: doc.totalWords
                    )
                }
            } else {
                emptyState
            }
        }
        .sheet(isPresented: $showBookmarks)      { if let d = document { BookmarksSheet(doc: d) } }
        .sheet(isPresented: $showVoicePicker)    { VoicePickerSheet() }
        .sheet(isPresented: $showSpeedPicker)    { SpeedPickerSheet() }
        .sheet(isPresented: $showTimer)          { SleepTimerSheet() }
        .sheet(isPresented: $showChapters)       { if let d = document { ChaptersSheet(doc: d) } }
        .sheet(isPresented: $showThemePicker)    { ThemePickerSheet() }
        .sheet(isPresented: $showAudioSettings)  { AudioSettingsSheet(docID: document?.id) }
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

    private func topBar(doc: ReadingDocument) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(doc.title)
                    .font(.system(.subheadline, design: .rounded).bold())
                    .foregroundColor(theme.text).lineLimit(1)
                if !doc.chapters.isEmpty && player.currentChapterIndex < doc.chapters.count {
                    Text(doc.chapters[player.currentChapterIndex].title)
                        .font(.caption2).foregroundColor(theme.subtext).lineLimit(1)
                }
            }
            Spacer()
            if sleepTimer.isActive {
                Button { showTimer = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: sleepTimer.isFadingOut ? "moon.zzz.fill" : "moon.fill")
                            .font(.caption2.bold())
                        Text(sleepTimer.displayTime)
                            .font(.system(.caption2, design: .monospaced).bold())
                    }
                    .foregroundColor(sleepTimer.isFadingOut ? .red : .speakAccent)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background((sleepTimer.isFadingOut ? Color.red : Color.speakAccent)
                        .opacity(0.15).cornerRadius(16))
                }
            }
            Button { showThemePicker = true } label: {
                Image(systemName: theme.icon).font(.subheadline).foregroundColor(theme.subtext)
            }
            HStack(spacing: 10) {
                Button { fontSize = max(12, fontSize - 2) } label: {
                    Image(systemName: "textformat.size.smaller").foregroundColor(theme.subtext)
                }
                Button { fontSize = min(30, fontSize + 2) } label: {
                    Image(systemName: "textformat.size.larger").foregroundColor(theme.subtext)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(theme.background.opacity(0.97))
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "waveform.and.magnifyingglass")
                .font(.system(size: 60)).foregroundColor(.speakSubtext)
            Text("No Document Open").font(.title2.bold()).foregroundColor(.speakText)
            Text("Go to Library and tap a book to start reading.")
                .foregroundColor(.speakSubtext).multilineTextAlignment(.center).padding(.horizontal, 40)
        }
    }

    private func addBookmark(doc: ReadingDocument) { showNoteInput = true }
}

// MARK: - Word Reader View

struct WordReaderView: View {
    let words: [String]
    let currentIndex: Int
    let fontSize: CGFloat
    let theme: ReadingTheme
    let autoScroll: Bool
    let scrollTrigger: Int
    let onWordTapped: (Int) -> Void

    // Large window — 200 back, 500 forward ensures current word always rendered
    private var windowStart: Int { max(0, currentIndex - 200) }
    private var windowEnd: Int   { min(words.count, currentIndex + 500) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                FlowLayout(spacing: 5) {
                    ForEach(windowStart..<windowEnd, id: \.self) { globalIdx in
                        let word      = words[globalIdx]
                        let isCurrent = globalIdx == currentIndex
                        let isPast    = globalIdx < currentIndex

                        Text(word)
                            .font(.system(size: isCurrent ? fontSize + 1 : fontSize,
                                          design: .serif)
                                .weight(isCurrent ? .bold : .regular))
                            .foregroundColor(
                                isCurrent ? theme.background :
                                isPast    ? theme.subtext     : theme.text
                            )
                            .padding(.horizontal, isCurrent ? 3 : 0)
                            .padding(.vertical,   isCurrent ? 2 : 0)
                            .background(
                                isCurrent
                                ? RoundedRectangle(cornerRadius: 3).fill(theme.highlight)
                                : nil
                            )
                            .id(globalIdx)
                            .onTapGesture { onWordTapped(globalIdx) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 240)
            }
            .onChange(of: currentIndex) { _, idx in
                guard autoScroll else { return }
                // No animation for word-by-word updates during playback — instant snap
                // keeps highlight visible without lag
                proxy.scrollTo(idx, anchor: .center)
            }
            .onChange(of: scrollTrigger) { _, _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    proxy.scrollTo(currentIndex, anchor: .center)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    proxy.scrollTo(currentIndex, anchor: .center)
                }
            }
        }
    }
}

// MARK: - Flow Layout

struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    struct Cache {
        var lines: [[(LayoutSubview, CGSize)]] = []
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let maxW = proposal.width ?? 320
        cache.lines = buildLines(subviews: subviews, maxWidth: maxW)
        var h: CGFloat = 0
        for (i, line) in cache.lines.enumerated() {
            h += line.map { $0.1.height }.max() ?? 0
            if i < cache.lines.count - 1 { h += spacing }
        }
        return CGSize(width: maxW, height: max(h, 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        if cache.lines.isEmpty {
            cache.lines = buildLines(subviews: subviews, maxWidth: bounds.width)
        }
        var y = bounds.minY
        for line in cache.lines {
            let lineH = line.map { $0.1.height }.max() ?? 0
            var x = bounds.minX
            for (view, size) in line {
                let yOff = (lineH - size.height) / 2
                view.place(at: CGPoint(x: x, y: y + yOff), proposal: .unspecified)
                x += size.width + spacing
            }
            y += lineH + spacing
        }
    }

    private func buildLines(subviews: Subviews, maxWidth: CGFloat) -> [[(LayoutSubview, CGSize)]] {
        var lines: [[(LayoutSubview, CGSize)]] = []
        var current: [(LayoutSubview, CGSize)] = []
        var lineW: CGFloat = 0
        for view in subviews {
            let size   = view.sizeThatFits(.unspecified)
            let needed = current.isEmpty ? size.width : size.width + spacing
            if !current.isEmpty && lineW + needed > maxWidth {
                lines.append(current); current = [(view, size)]; lineW = size.width
            } else {
                if !current.isEmpty { lineW += spacing }
                current.append((view, size)); lineW += size.width
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }
}

// MARK: - Audio Only View

struct AudioOnlyView: View {
    let doc: ReadingDocument
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var sleepTimer: SleepTimerService
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        let theme = themeManager.current
        VStack(spacing: 28) {
            Spacer()
            WaveformAnimation(isPlaying: player.state == .playing, color: theme.highlight).frame(height: 70)
            VStack(spacing: 8) {
                Text(doc.title).font(.system(.title2, design: .rounded).bold())
                    .foregroundColor(theme.text).multilineTextAlignment(.center)
                Text(doc.author).font(.subheadline).foregroundColor(theme.subtext)
                if player.currentChapterIndex < doc.chapters.count {
                    Text(doc.chapters[player.currentChapterIndex].title)
                        .font(.caption).foregroundColor(theme.highlight)
                }
            }.padding(.horizontal, 32)
            Text("Word \(player.currentWordIndex + 1) of \(doc.totalWords)")
                .font(.caption).foregroundColor(theme.subtext)
            if sleepTimer.isActive { timerRing(theme: theme) }
            Spacer()
        }
    }

    func timerRing(theme: ReadingTheme) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.speakSurface, lineWidth: 6).frame(width: 80, height: 80)
                Circle().trim(from: 0, to: CGFloat(1.0 - sleepTimer.progress))
                    .stroke(sleepTimer.isFadingOut ? Color.red : theme.highlight,
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .frame(width: 80, height: 80).rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: sleepTimer.remainingSeconds)
                VStack(spacing: 1) {
                    Image(systemName: "moon.fill").font(.caption2)
                        .foregroundColor(sleepTimer.isFadingOut ? .red : theme.highlight)
                    Text(sleepTimer.displayTime)
                        .font(.system(.caption, design: .monospaced).bold()).foregroundColor(theme.text)
                }
            }
            Text("Sleep timer").font(.caption2).foregroundColor(theme.subtext)
        }
    }
}

// MARK: - Waveform Animation

struct WaveformAnimation: View {
    let isPlaying: Bool
    var color: Color = .speakAccent
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<20, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4)
                    .frame(height: isPlaying
                           ? [20,35,55,45,70,60,40,75,50,30,
                              65,45,55,35,70,40,60,30,50,20][i % 20] : 8)
                    .animation(isPlaying
                        ? .easeInOut(duration: 0.4 + Double(i)*0.03)
                            .repeatForever(autoreverses: true).delay(Double(i)*0.05)
                        : .default, value: isPlaying)
            }
        }
    }
}

// MARK: - Slider View
// UISlider wrapper — seeks ONLY when user lifts finger (touchUpInside/touchUpOutside).
// SwiftUI Slider's Binding.set fires on every player word update causing spurious seeks.

struct SliderView: View {
    let currentWordIndex: Int
    let totalWords: Int
    let sentences: [Sentence]
    let onSeek: (Int) -> Void

    var body: some View {
        UISliderRepresentable(
            value: Double(currentWordIndex),
            maxValue: Double(max(1, totalWords - 1)),
            sentences: sentences,
            onSeek: onSeek
        )
        .frame(height: 28)
        .accentColor(.speakAccent)
    }
}

struct UISliderRepresentable: UIViewRepresentable {
    let value: Double
    let maxValue: Double
    let sentences: [Sentence]
    let onSeek: (Int) -> Void

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.minimumValue = 0
        slider.maximumValue = Float(maxValue)
        slider.tintColor = UIColor(Color.speakAccent)
        // Only seek on touch-up — not on every value change
        slider.addTarget(context.coordinator, action: #selector(Coordinator.onTouchUp(_:)), for: .touchUpInside)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.onTouchUp(_:)), for: .touchUpOutside)
        return slider
    }

    func updateUIView(_ slider: UISlider, context: Context) {
        // Only update slider position when user is NOT dragging
        if !slider.isTracking {
            slider.value = Float(value)
        }
        context.coordinator.sentences = sentences
        context.coordinator.onSeek = onSeek
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(sentences: sentences, onSeek: onSeek)
    }

    class Coordinator: NSObject {
        var sentences: [Sentence]
        var onSeek: (Int) -> Void

        init(sentences: [Sentence], onSeek: @escaping (Int) -> Void) {
            self.sentences = sentences
            self.onSeek = onSeek
        }

        @objc func onTouchUp(_ slider: UISlider) {
            let wordIdx = Int(slider.value)
            let sentIdx = sentences.firstIndex(where: {
                wordIdx >= $0.wordStartIndex && wordIdx <= $0.wordEndIndex
            }) ?? sentences.firstIndex(where: {
                $0.wordStartIndex >= wordIdx
            }) ?? 0
            print("🎚 sliderTouchUp word=\(wordIdx) -> sentIdx=\(sentIdx)")
            onSeek(sentIdx)
        }
    }
}

// MARK: - Player Controls Panel

struct PlayerControlsPanel: View {
    let doc: ReadingDocument
    @Binding var audioOnlyMode: Bool
    @Binding var focusMode: Bool
    @Binding var showVoicePicker: Bool
    @Binding var showSpeedPicker: Bool
    @Binding var showBookmarks: Bool
    @Binding var showTimer: Bool
    @Binding var showChapters: Bool
    @Binding var showThemePicker: Bool
    @Binding var showAudioSettings: Bool
    @Binding var autoScroll: Bool
    let theme: ReadingTheme
    let onBookmark: () -> Void
    let onFocusToggle: () -> Void   // NEW: replaces the inline toggle

    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var sleepTimer: SleepTimerService

    var body: some View {
        VStack(spacing: 0) {
            Divider().background(Color.speakSurface)
            VStack(spacing: 14) {
                VStack(spacing: 4) {
                    SliderView(
                        currentWordIndex: player.currentWordIndex,
                        totalWords: doc.totalWords,
                        sentences: doc.sentences,
                        onSeek: { sentIdx in player.seekToSentence(sentIdx) }
                    )
                    .accentColor(theme.highlight)
                    HStack {
                        Text(timeStr(player.currentWordIndex))
                        Spacer()
                        Text("-\(timeStr(doc.totalWords - player.currentWordIndex))")
                    }
                    .font(.caption2).foregroundColor(theme.subtext)
                }

                HStack(spacing: 24) {
                    Button { showSpeedPicker = true } label: {
                        Text(player.displayRate)
                            .font(.system(.subheadline, design: .monospaced).bold())
                            .foregroundColor(theme.highlight)
                            .frame(width: 48, height: 34)
                            .background(Color.speakSurface.cornerRadius(8))
                    }
                    Button { player.skipBackward(words: 20) } label: {
                        Image(systemName: "gobackward.10").font(.title2).foregroundColor(theme.text)
                    }
                    PlayPauseButton(theme: theme)
                    Button { player.skipForward(words: 20) } label: {
                        Image(systemName: "goforward.10").font(.title2).foregroundColor(theme.text)
                    }
                    Button { showAudioSettings = true } label: {
                        Image(systemName: "waveform").font(.title2).foregroundColor(theme.subtext)
                            .frame(width: 48, height: 34)
                    }
                }

                HStack(spacing: 0) {
                    iconBtn("bookmark.fill",         "Mark",     theme.subtext) { onBookmark() }
                    Spacer()
                    iconBtn("list.bullet.rectangle", "Contents", theme.subtext) { showChapters = true }
                    Spacer()
                    timerButton
                    Spacer()
                    iconBtn(focusMode ? "text.aligncenter" : "text.alignleft",
                            "Focus",
                            focusMode ? theme.highlight : theme.subtext) {
                        onFocusToggle()
                    }
                    Spacer()
                    iconBtn(audioOnlyMode ? "text.alignleft" : "headphones",
                            audioOnlyMode ? "Text" : "Audio",
                            audioOnlyMode ? theme.highlight : theme.subtext) {
                        withAnimation(.spring()) { audioOnlyMode.toggle() }
                    }
                }
                .padding(.horizontal, 6)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(
                (theme.isDark ? Color.speakCard : theme.surface)
                    .shadow(color: .black.opacity(0.2), radius: 16, y: -8)
                    .ignoresSafeArea(edges: .bottom)
            )
        }
    }

    private var timerButton: some View {
        Button { showTimer = true } label: {
            VStack(spacing: 2) {
                Image(systemName: sleepTimer.isActive
                      ? (sleepTimer.isFadingOut ? "moon.zzz.fill" : "moon.fill") : "moon")
                .font(.system(size: 13))
                .foregroundColor(sleepTimer.isFadingOut ? .red
                                 : sleepTimer.isActive  ? theme.highlight : theme.subtext)
                Text(sleepTimer.isActive ? sleepTimer.displayTime : "Timer")
                    .font(.system(size: 9, design: sleepTimer.isActive ? .monospaced : .default))
                    .foregroundColor(sleepTimer.isFadingOut ? .red
                                     : sleepTimer.isActive  ? theme.highlight : theme.subtext)
            }
            .padding(5)
            .background(sleepTimer.isActive
                ? (sleepTimer.isFadingOut ? Color.red : theme.highlight).opacity(0.12) : Color.clear)
            .cornerRadius(7)
        }
    }

    private func iconBtn(_ icon: String, _ label: String, _ color: Color,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 13))
                Text(label).font(.system(size: 9))
            }.foregroundColor(color)
        }
    }

    private func timeStr(_ w: Int) -> String {
        let s = w * 60 / max(1, 180)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Play/Pause Button (debounced)

struct PlayPauseButton: View {
    @EnvironmentObject var player: AudioPlayerService
    let theme: ReadingTheme
    @State private var lastTapTime: Date = .distantPast

    var body: some View {
        Button {
            let now = Date()
            guard now.timeIntervalSince(lastTapTime) > 0.3 else { return }
            lastTapTime = now
            if player.state == .playing { player.pause() } else { player.play() }
        } label: {
            ZStack {
                Circle().fill(theme.highlight).frame(width: 62, height: 62)
                Image(systemName: player.state == .playing ? "pause.fill" : "play.fill")
                    .font(.title2).foregroundColor(.white)
            }
        }
        .shadow(color: theme.highlight.opacity(0.4), radius: 12)
    }
}

// MARK: - Mini Player Bar

struct MiniPlayerBar: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var sleepTimer: SleepTimerService

    var body: some View {
        HStack(spacing: 14) {
            if let doc = library.currentDocument {
                Image(systemName: doc.type.icon).foregroundColor(doc.type.color)
                    .frame(width: 34, height: 34).background(Color.speakSurface.cornerRadius(8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(doc.title).font(.caption.bold()).foregroundColor(.speakText).lineLimit(1)
                    Text("Word \(player.currentWordIndex + 1)")
                        .font(.caption2).foregroundColor(.speakSubtext)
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
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.speakCard.cornerRadius(16).shadow(color: .black.opacity(0.3), radius: 10))
        .padding(.horizontal, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
