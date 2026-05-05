import SwiftUI
import AVFoundation

struct ReaderView: View {
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var sleepTimer: SleepTimerService
    @EnvironmentObject var themeManager: ThemeManager

    @State private var showBookmarks    = false
    @State private var showVoicePicker  = false
    @State private var showSpeedPicker  = false
    @State private var showTimer        = false
    @State private var showChapters     = false
    @State private var showThemePicker  = false
    @State private var showAudioSettings = false
    @State private var bookmarkNote     = ""
    @State private var showNoteInput    = false
    @State private var fontSize: CGFloat = 18
    @State private var audioOnlyMode    = false
    @State private var focusMode        = false   // paragraph context view
    @State private var autoScroll       = true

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
                        // Focus mode: sentence-level context view
                        FocusModeView(
                            words: doc.words,
                            sentences: doc.sentences,
                            currentSentenceIndex: player.currentSentenceIndex,
                            fontSize: fontSize,
                            theme: theme,
                            onTapSentence: { sentIdx in
                                player.seekToSentence(sentIdx)
                            }
                        )
                    } else {
                        // Standard word-highlight view
                        TappableReaderView(
                            words: doc.words,
                            currentIndex: player.currentWordIndex,
                            fontSize: fontSize,
                            autoScroll: autoScroll,
                            theme: theme,
                            onWordTapped: { index in
                                player.seek(to: index)
                                if player.state != .playing { player.play() }
                                library.updateProgress(docID: doc.id, wordIndex: index)
                            },
                            onProgressChanged: { index in
                                library.updateProgress(docID: doc.id, wordIndex: index)
                            }
                        )
                    }

                    PlayerControlsPanel(
                        doc: doc,
                        audioOnlyMode:    $audioOnlyMode,
                        focusMode:        $focusMode,
                        showVoicePicker:  $showVoicePicker,
                        showSpeedPicker:  $showSpeedPicker,
                        showBookmarks:    $showBookmarks,
                        showTimer:        $showTimer,
                        showChapters:     $showChapters,
                        showThemePicker:  $showThemePicker,
                        showAudioSettings: $showAudioSettings,
                        autoScroll:       $autoScroll,
                        theme:            theme,
                        onBookmark:       { addBookmark(doc: doc) }
                    )
                }
            } else {
                emptyState
            }
        }
        // Sheets
        .sheet(isPresented: $showBookmarks)     { if let d = document { BookmarksSheet(doc: d) } }
        .sheet(isPresented: $showVoicePicker)   { VoicePickerSheet() }
        .sheet(isPresented: $showSpeedPicker)   { SpeedPickerSheet() }
        .sheet(isPresented: $showTimer)         { SleepTimerSheet() }
        .sheet(isPresented: $showChapters)      { if let d = document { ChaptersSheet(doc: d) } }
        .sheet(isPresented: $showThemePicker)   { ThemePickerSheet() }
        .sheet(isPresented: $showAudioSettings) { AudioSettingsSheet(docID: document?.id) }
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
        // Push widget data whenever progress changes
        .onChange(of: player.currentWordIndex) { idx in
            if let doc = document {
                WidgetSharedData.save(
                    title: doc.title, author: doc.author,
                    progress: Double(idx) / Double(max(1, doc.totalWords)),
                    wordIndex: idx, totalWords: doc.totalWords
                )
            }
        }
    }

    // MARK: - Top Bar

    private func topBar(doc: ReadingDocument) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(doc.title)
                    .font(.system(.subheadline, design: .rounded).bold())
                    .foregroundColor(theme.text).lineLimit(1)
                // Chapter name if detected
                if !doc.chapters.isEmpty && player.currentChapterIndex < doc.chapters.count {
                    Text(doc.chapters[player.currentChapterIndex].title)
                        .font(.caption2).foregroundColor(theme.subtext).lineLimit(1)
                }
            }

            Spacer()

            // Timer pill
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
                    .background((sleepTimer.isFadingOut ? Color.red : Color.speakAccent).opacity(0.15).cornerRadius(16))
                }
                .transition(.scale.combined(with: .opacity))
            }

            // Theme button
            Button { showThemePicker = true } label: {
                Image(systemName: theme.icon)
                    .font(.subheadline).foregroundColor(theme.subtext)
            }

            // Font size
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
        .animation(.spring(response: 0.3), value: sleepTimer.isActive)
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

// MARK: - Tappable Reader View

struct TappableReaderView: UIViewRepresentable {
    let words: [String]
    let currentIndex: Int
    let fontSize: CGFloat
    let autoScroll: Bool
    let theme: ReadingTheme
    let onWordTapped: (Int) -> Void
    let onProgressChanged: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(words: words, fontSize: fontSize, theme: theme, onWordTapped: onWordTapped)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.backgroundColor = UIColor(theme.background)
        scrollView.showsVerticalScrollIndicator = true
        scrollView.alwaysBounceVertical = true

        let textView = TappableTextView()
        textView.backgroundColor = .clear
        textView.isEditable = false
        textView.isSelectable = false
        textView.isScrollEnabled = false
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 20, bottom: 220, right: 20)
        textView.translatesAutoresizingMaskIntoConstraints = false

        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.handleTap(_:)))
        textView.addGestureRecognizer(tap)

        scrollView.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: scrollView.topAnchor),
            textView.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            textView.widthAnchor.constraint(equalTo: scrollView.widthAnchor),
        ])

        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.updateWords(words, fontSize: fontSize, theme: theme)
        context.coordinator.highlight(index: currentIndex, recolourAll: true)
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        let coord = context.coordinator
        let needsRebuild = coord.words != words || coord.fontSize != fontSize || coord.theme.rawValue != theme.rawValue
        if needsRebuild {
            scrollView.backgroundColor = UIColor(theme.background)
            coord.theme = theme
            coord.updateWords(words, fontSize: fontSize, theme: theme)
            coord.highlight(index: currentIndex, recolourAll: true)
            return
        }
        coord.highlight(index: currentIndex, recolourAll: false)
        if autoScroll && !coord.scrollLocked {
            coord.scrollToWord(index: currentIndex, in: scrollView)
        }
    }

    // MARK: Coordinator
    class Coordinator: NSObject {
        var words: [String]
        var fontSize: CGFloat
        var theme: ReadingTheme
        var onWordTapped: (Int) -> Void
        weak var textView: TappableTextView?
        weak var scrollView: UIScrollView?
        var wordRanges: [NSRange] = []
        var currentHighlightIndex: Int = -1
        var scrollLocked = false
        private var scrollLockTimer: Timer?

        init(words: [String], fontSize: CGFloat, theme: ReadingTheme, onWordTapped: @escaping (Int) -> Void) {
            self.words = words; self.fontSize = fontSize
            self.theme = theme; self.onWordTapped = onWordTapped
        }

        func updateWords(_ words: [String], fontSize: CGFloat, theme: ReadingTheme) {
            self.words = words; self.fontSize = fontSize; self.theme = theme
            wordRanges = []; currentHighlightIndex = -1
            let full = NSMutableAttributedString()
            let body = UIFont(name: "Georgia", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
            let para = NSMutableParagraphStyle(); para.lineSpacing = 8; para.lineBreakMode = .byWordWrapping
            for (i, word) in words.enumerated() {
                let start = full.length
                full.append(NSAttributedString(string: word, attributes: [
                    .font: body, .foregroundColor: UIColor(theme.text), .paragraphStyle: para
                ]))
                wordRanges.append(NSRange(location: start, length: full.length - start))
                if i < words.count - 1 {
                    full.append(NSAttributedString(string: " ", attributes: [
                        .font: body, .foregroundColor: UIColor(theme.text), .paragraphStyle: para
                    ]))
                }
            }
            textView?.attributedText = full
            textView?.backgroundColor = UIColor(theme.background)
        }

        func highlight(index: Int, recolourAll: Bool) {
            guard let tv = textView, let text = tv.attributedText,
                  index >= 0, index < wordRanges.count else { return }
            guard index != currentHighlightIndex || recolourAll else { return }
            let body = UIFont(name: "Georgia", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
            let bold = UIFont(name: "Georgia-Bold", size: fontSize) ?? UIFont.boldSystemFont(ofSize: fontSize)
            let mut = NSMutableAttributedString(attributedString: text)
            if recolourAll {
                for i in 0..<wordRanges.count {
                    mut.addAttributes([
                        .foregroundColor: i < index ? UIColor(theme.subtext) : UIColor(theme.text),
                        .backgroundColor: UIColor.clear, .font: body
                    ], range: wordRanges[i])
                }
            } else if currentHighlightIndex >= 0 && currentHighlightIndex < wordRanges.count {
                let wasAhead = currentHighlightIndex > index
                mut.addAttributes([
                    .backgroundColor: UIColor.clear,
                    .foregroundColor: wasAhead ? UIColor(theme.text) : UIColor(theme.subtext),
                    .font: body
                ], range: wordRanges[currentHighlightIndex])
            }
            mut.addAttributes([
                .backgroundColor: UIColor(theme.highlight),
                .foregroundColor: UIColor(theme.background),
                .font: bold
            ], range: wordRanges[index])
            tv.attributedText = mut
            currentHighlightIndex = index
        }

        func scrollToWord(index: Int, in scrollView: UIScrollView) {
            guard let tv = textView, index >= 0, index < wordRanges.count else { return }
            let range = wordRanges[index]
            guard let sp = tv.position(from: tv.beginningOfDocument, offset: range.location),
                  let ep = tv.position(from: sp, offset: range.length),
                  let tr = tv.textRange(from: sp, to: ep) else { return }
            let rect = tv.firstRect(for: tr)
            guard rect.origin.y.isFinite, rect.origin.y > 0 else { return }
            let target = max(0, min(rect.midY - scrollView.bounds.height / 2,
                                    scrollView.contentSize.height - scrollView.bounds.height))
            let mid = scrollView.contentOffset.y + scrollView.bounds.height / 2
            if abs(rect.midY - mid) > scrollView.bounds.height * 0.20 {
                scrollView.setContentOffset(CGPoint(x: 0, y: target), animated: true)
            }
        }

        @objc func handleTap(_ r: UITapGestureRecognizer) {
            guard let tv = textView else { return }
            let pt = r.location(in: tv)
            let adj = CGPoint(x: pt.x - tv.textContainerInset.left,
                              y: pt.y - tv.textContainerInset.top)
            let ci = tv.layoutManager.characterIndex(for: adj, in: tv.textContainer,
                                                      fractionOfDistanceBetweenInsertionPoints: nil)
            for (wi, range) in wordRanges.enumerated() {
                guard NSLocationInRange(ci, range) else { continue }
                lockScroll(for: 1.2)
                if let sv = scrollView { scrollToWord(index: wi, in: sv) }
                flashWord(at: wi, in: tv)
                DispatchQueue.main.async { [weak self] in self?.onWordTapped(wi) }
                return
            }
        }

        private func lockScroll(for seconds: TimeInterval) {
            scrollLockTimer?.invalidate(); scrollLocked = true
            scrollLockTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
                self?.scrollLocked = false
            }
        }

        private func flashWord(at index: Int, in tv: UITextView) {
            guard index < wordRanges.count else { return }
            let range = wordRanges[index]
            guard let sp = tv.position(from: tv.beginningOfDocument, offset: range.location),
                  let ep = tv.position(from: sp, offset: range.length),
                  let tr = tv.textRange(from: sp, to: ep) else { return }
            let rect = tv.firstRect(for: tr)
            let flash = UIView(frame: rect.insetBy(dx: -3, dy: -2))
            flash.backgroundColor = UIColor(theme.highlight).withAlphaComponent(0.4)
            flash.layer.cornerRadius = 4
            tv.addSubview(flash)
            UIView.animate(withDuration: 0.28, delay: 0, options: .curveEaseOut) {
                flash.alpha = 0; flash.transform = CGAffineTransform(scaleX: 1.12, y: 1.25)
            } completion: { _ in flash.removeFromSuperview() }
        }
    }
}

class TappableTextView: UITextView {
    override var canBecomeFirstResponder: Bool { false }
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { false }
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
            WaveformAnimation(isPlaying: player.state == .playing, color: theme.highlight)
                .frame(height: 70)
            VStack(spacing: 8) {
                Text(doc.title).font(.system(.title2, design: .rounded).bold())
                    .foregroundColor(theme.text).multilineTextAlignment(.center)
                Text(doc.author).font(.subheadline).foregroundColor(theme.subtext)
                if player.currentChapterIndex < doc.chapters.count {
                    Text(doc.chapters[player.currentChapterIndex].title)
                        .font(.caption).foregroundColor(theme.highlight)
                }
            }
            .padding(.horizontal, 32)
            Text("Word \(player.currentWordIndex + 1) of \(doc.totalWords)")
                .font(.caption).foregroundColor(theme.subtext)
            if sleepTimer.isActive { audioModeTimerRing(theme: theme) }
            Spacer()
        }
    }

    func audioModeTimerRing(theme: ReadingTheme) -> some View {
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
                    .frame(height: isPlaying ? [20,35,55,45,70,60,40,75,50,30,
                                                65,45,55,35,70,40,60,30,50,20][i % 20] : 8)
                    .animation(isPlaying
                        ? .easeInOut(duration: 0.4 + Double(i)*0.03).repeatForever(autoreverses: true).delay(Double(i)*0.05)
                        : .default, value: isPlaying)
            }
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

    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var sleepTimer: SleepTimerService

    var body: some View {
        VStack(spacing: 0) {
            Divider().background(Color.speakSurface)
            VStack(spacing: 14) {

                // Progress slider
                VStack(spacing: 4) {
                    Slider(value: Binding(
                        get: { Double(player.currentWordIndex) },
                        set: { player.seek(to: Int($0)) }
                    ), in: 0...Double(max(1, doc.totalWords - 1)))
                    .accentColor(theme.highlight)
                    HStack {
                        Text(timeString(for: player.currentWordIndex))
                        Spacer()
                        Text("-\(timeString(for: doc.totalWords - player.currentWordIndex))")
                    }
                    .font(.caption2).foregroundColor(theme.subtext)
                }

                // Transport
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
                    Button {
                        if player.state == .playing { player.pause() } else { player.play() }
                    } label: {
                        ZStack {
                            Circle().fill(theme.highlight).frame(width: 62, height: 62)
                            Image(systemName: player.state == .playing ? "pause.fill" : "play.fill")
                                .font(.title2).foregroundColor(theme.background == .black ? .black : .white)
                        }
                    }
                    .shadow(color: theme.highlight.opacity(0.4), radius: 12)
                    Button { player.skipForward(words: 20) } label: {
                        Image(systemName: "goforward.10").font(.title2).foregroundColor(theme.text)
                    }
                    Button { showAudioSettings = true } label: {
                        Image(systemName: "waveform").font(.title2).foregroundColor(theme.subtext)
                            .frame(width: 48, height: 34)
                    }
                }

                // Secondary row — 6 buttons
                HStack(spacing: 0) {
                    iconBtn("bookmark.fill",           "Mark",     theme.subtext, action: onBookmark)
                    Spacer()
                    iconBtn("list.bullet.rectangle",   "Contents", theme.subtext) { showChapters = true }
                    Spacer()
                    // Timer
                    Button { showTimer = true } label: {
                        VStack(spacing: 2) {
                            Image(systemName: sleepTimer.isActive
                                  ? (sleepTimer.isFadingOut ? "moon.zzz.fill" : "moon.fill") : "moon")
                            .font(.system(size: 13))
                            .foregroundColor(sleepTimer.isFadingOut ? .red
                                             : sleepTimer.isActive ? theme.highlight : theme.subtext)
                            Text(sleepTimer.isActive ? sleepTimer.displayTime : "Timer")
                                .font(.system(size: 9, design: sleepTimer.isActive ? .monospaced : .default))
                                .foregroundColor(sleepTimer.isFadingOut ? .red
                                                 : sleepTimer.isActive ? theme.highlight : theme.subtext)
                        }
                        .padding(5)
                        .background(sleepTimer.isActive
                            ? (sleepTimer.isFadingOut ? Color.red : theme.highlight).opacity(0.12)
                            : Color.clear)
                        .cornerRadius(7)
                        .scaleEffect(sleepTimer.isFadingOut ? 1.08 : 1.0)
                        .animation(sleepTimer.isFadingOut
                            ? .easeInOut(duration: 0.65).repeatForever(autoreverses: true) : .default,
                            value: sleepTimer.isFadingOut)
                    }
                    Spacer()
                    // Focus mode
                    iconBtn(focusMode ? "text.aligncenter" : "text.alignleft",
                            focusMode ? "Focus" : "Focus",
                            focusMode ? theme.highlight : theme.subtext) {
                        withAnimation(.spring()) { focusMode.toggle() }
                    }
                    Spacer()
                    // Audio only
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

    private func iconBtn(_ icon: String, _ label: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 13))
                Text(label).font(.system(size: 9))
            }
            .foregroundColor(color)
        }
    }

    private func timeString(for w: Int) -> String {
        let s = w * 60 / max(1, 180); return String(format: "%d:%02d", s/60, s%60)
    }
}

// MARK: - Mini Player Bar

struct MiniPlayerBar: View {
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var sleepTimer: SleepTimerService
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        HStack(spacing: 14) {
            if let doc = library.currentDocument {
                Image(systemName: doc.type.icon).foregroundColor(doc.type.color)
                    .frame(width: 34, height: 34).background(Color.speakSurface.cornerRadius(8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(doc.title).font(.caption.bold()).foregroundColor(.speakText).lineLimit(1)
                    HStack(spacing: 5) {
                        Text("Word \(player.currentWordIndex + 1)").font(.caption2).foregroundColor(.speakSubtext)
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
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.speakCard.cornerRadius(16).shadow(color: .black.opacity(0.3), radius: 10))
        .padding(.horizontal, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
