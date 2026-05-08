import Foundation
import AVFoundation
import MediaPlayer
import AudioToolbox
import Combine
import Intents

// MARK: - Voice Option

struct VoiceOption: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let language: String
    let quality: String
    let isEnhanced: Bool

    init(voice: AVSpeechSynthesisVoice) {
        self.id         = voice.identifier
        self.name       = voice.name
        self.language   = voice.language
        self.isEnhanced = voice.quality == .enhanced || voice.quality == .premium
        self.quality    = voice.quality == .premium  ? "Premium"  :
                          voice.quality == .enhanced ? "Enhanced" : "Standard"
    }
}

// MARK: - Player State
nonisolated enum PlayerState: Equatable, Sendable { case idle, playing, paused }

// MARK: - Stamped Utterance
// Every utterance carries the generation it was created in.
// didFinish only acts if the utterance's generation matches current.
private class StampedUtterance: AVSpeechUtterance {
    var generation: Int = 0
    var sentenceIndex: Int = 0
}

// MARK: - AudioPlayerService

class AudioPlayerService: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {

    // MARK: Published (all written on main thread only)
    @Published var state: PlayerState = .idle
    @Published var currentWordIndex: Int = 0
    @Published var currentSentenceIndex: Int = 0
    @Published var speakingRate: Float = AVSpeechUtteranceDefaultSpeechRate
    @Published var pitchMultiplier: Float = 1.0
    @Published var selectedVoice: VoiceOption?
    // Cached voice ID safe to read from any thread
    private var cachedVoiceID: String?
    @Published var availableVoices: [VoiceOption] = []
    @Published var currentDocumentID: UUID?
    @Published var currentChapterIndex: Int = 0

    // MARK: Private
    private let synth = AVSpeechSynthesizer()
    private let kokoroPlayer = KokoroPlayer()

    private var sentences: [Sentence] = []
    private var words: [String] = []
    private var chapters: [Chapter] = []
    private var docTotal = 0

    // Generation counter — bumped on every load/seek/stop
    // Each StampedUtterance carries the generation it was born in.
    // didFinish ignores utterances from old generations.
    private var generation: Int = 0

    // The sentence index the NEXT speak() call will use
    private var playhead: Int = 0

    // Bluetooth resume
    private var routeObserver: NSObjectProtocol?
    private var wasPlayingBeforeDisconnect = false

    // Callbacks (set once at app level, never reassigned)
    var onWordChange: ((Int) -> Void)?
    var onChapterEnd: ((Int) -> Void)?

    override init() {
        super.init()
        synth.delegate = self
        loadVoices()
        setupRemoteControls()
        setupRouteObserver()
        donateSiriActivity()
    }

    // MARK: - Voices

    func loadVoices() {
        DispatchQueue.global(qos: .utility).async {
            let all = AVSpeechSynthesisVoice.speechVoices()
                .filter { $0.language.hasPrefix("en") }
                .map { VoiceOption(voice: $0) }
                .sorted { ($0.isEnhanced ? 0 : 1) < ($1.isEnhanced ? 0 : 1) }
            DispatchQueue.main.async {
                self.availableVoices = all
                if self.selectedVoice == nil {
                    self.selectedVoice = all.first(where: { $0.isEnhanced }) ?? all.first
                    self.cachedVoiceID = self.selectedVoice?.id
                }
            }
        }
    }

    // MARK: - Load

    @MainActor func load(document: ReadingDocument, startAt wordIndex: Int = 0) {
        assert(Thread.isMainThread)
        hardStop()
        // Kokoro model is loaded when voice is selected in picker
        sentences = document.sentences
        words     = document.words
        docTotal  = document.totalWords
        currentDocumentID = document.id

        // Always recompute chapter sentenceIndices from live sentence array.
        // This fixes stale values stored on disk from before the fix.
        chapters = document.chapters.map { ch in
            var fixed = ch
            if !sentences.isEmpty {
                fixed.sentenceIndex = sentences.firstIndex(where: {
                    $0.wordStartIndex >= ch.wordIndex
                }) ?? 0
            }
            return fixed
        }

        if let vid = document.preferredVoiceID,
           let v   = availableVoices.first(where: { $0.id == vid }) {
            selectedVoice = v
        }
        pitchMultiplier = document.preferredPitch
        if let r = document.preferredRate { speakingRate = r }

        // Use sentenceFor only for initial position — chapters use stored sentenceIndex
        let si = sentenceFor(word: wordIndex)
        playhead             = si
        currentSentenceIndex = si
        currentWordIndex     = sentences.isEmpty ? wordIndex : sentences[si].wordStartIndex
        state                = .idle
        cachedVoiceID = selectedVoice?.id
        updateNowPlaying()
        // Pre-compute phonemes for all sentences if Kokoro is selected
        let isKokoroActive = UserDefaults.standard.string(forKey: "voiceSource") == "kokoro"
        if isKokoroActive && KokoroEngine.shared.isLoaded {
            let british = (KokoroManager.shared.selectedVoice.accent == "British")
            let items: [(index: Int, text: String, british: Bool)] = sentences.enumerated().map {
                (index: $0.offset, text: $0.element.text, british: british)
            }
            KokoroEngine.shared.precomputePhonemes(sentences: items)
        }
    }

    // MARK: - Transport

    @MainActor func play() {
        assert(Thread.isMainThread)
        guard state != .playing else { return }
        guard !sentences.isEmpty || !words.isEmpty else { return }

        if state == .paused && synth.isPaused {
            synth.continueSpeaking()
            // state updated in didContinue
            return
        }
        state = .playing
        speakAt(playhead)
    }

    @MainActor func pause() {
        assert(Thread.isMainThread)
        guard state == .playing else { return }
        synth.pauseSpeaking(at: .word)
        // state updated in didPause
    }

    @MainActor func seek(to wordIndex: Int) {
        assert(Thread.isMainThread)
        let wasPlaying = state == .playing
        hardStop()                        // bumps generation — all pending didFinish ignored
        let clamped = max(0, min(wordIndex, max(0, docTotal - 1)))
        let si      = sentenceFor(word: clamped)
        playhead             = si
        currentSentenceIndex = si
        currentWordIndex     = clamped
        if wasPlaying { play() }
    }

    @MainActor func seekToSentence(_ idx: Int) {
        guard !sentences.isEmpty, idx >= 0, idx < sentences.count else { return }
        let wasPlaying = state == .playing
        hardStop()
        generation += 1
        playhead             = idx
        currentSentenceIndex = idx
        currentWordIndex     = sentences[idx].wordStartIndex
        if wasPlaying { play() }
    }

    @MainActor func seekToChapter(_ idx: Int) {
        guard idx >= 0, idx < chapters.count else { return }
        currentChapterIndex = idx
        let chapter = chapters[idx]
        
        // Use the pre-computed sentenceIndex stored in the Chapter struct.
        // This was set at parse time by finding sentences.firstIndex(where:
        // { $0.wordStartIndex >= chapter.wordIndex }) so it's exact — no drift.
        if !sentences.isEmpty && chapter.sentenceIndex < sentences.count {
            let wasPlaying = state == .playing
            hardStop()
            generation += 1
            playhead             = chapter.sentenceIndex
            currentSentenceIndex = chapter.sentenceIndex
            currentWordIndex     = sentences[chapter.sentenceIndex].wordStartIndex
            print("🔴 seekToChapter[\(idx)] '\(chapter.title)' sentIdx=\(chapter.sentenceIndex) wordIdx=\(chapter.wordIndex) wordStart=\(sentences[chapter.sentenceIndex].wordStartIndex)")
            if wasPlaying { play() }
        } else {
            seek(to: chapter.wordIndex)
        }
    }

    @MainActor func skipForward(words n: Int = 30)  { seek(to: currentWordIndex + n) }
    @MainActor func skipBackward(words n: Int = 30) { seek(to: max(0, currentWordIndex - n)) }

    /// Full stop — halts playback and resets to idle so the mini player hides.
    @MainActor func stop() {
        hardStop()
        // Reset position so mini bar disappears (state == .idle hides it in ContentView)
    }
    @MainActor func nextSentence() { seekToSentence(currentSentenceIndex + 1) }
    @MainActor func prevSentence() { seekToSentence(max(0, currentSentenceIndex - 1)) }

    // MARK: - Rate / Pitch

    @MainActor func setRate(_ rate: Float) {
        speakingRate = rate
        if state == .playing {
            // Bump generation so the in-flight utterance's didFinish is ignored
            let savedPlayhead = playhead
            hardStop()
            playhead = savedPlayhead
            play()
        }
    }

    @MainActor func setPitch(_ pitch: Float) {
        pitchMultiplier = max(0.5, min(2.0, pitch))
        if state == .playing {
            let savedPlayhead = playhead
            hardStop()
            playhead = savedPlayhead
            play()
        }
    }

    var displayRate: String {
        String(format: "%.1fx", speakingRate / AVSpeechUtteranceDefaultSpeechRate)
    }

    // MARK: - Core: hardStop

    /// Unconditionally stops the synthesizer and bumps the generation counter.
    /// Any didFinish callbacks from utterances before this call will see
    /// utterance.generation != self.generation and silently return.
    private func hardStop() {
        synth.stopSpeaking(at: .immediate)
        kokoroPlayer.stop()
        KokoroEngine.shared.cancelCurrentSynthesis()
        generation += 1
        state = .idle
    }

    // MARK: - Core: speakAt

    @MainActor private func speakAt(_ sentIdx: Int) {
        assert(Thread.isMainThread)

        if sentences.isEmpty {
            speakChunk(from: currentWordIndex)
            return
        }

        guard sentIdx >= 0, sentIdx < sentences.count else {
            state = .idle
            return
        }

        let sentence = sentences[sentIdx]
        checkChapter(wordIndex: sentence.wordStartIndex)

        currentSentenceIndex = sentIdx
        currentWordIndex     = sentence.wordStartIndex
        onWordChange?(sentence.wordStartIndex)

        // Resolve voice ID first — always, before any branching
        let isKokoroSelected = UserDefaults.standard.string(forKey: "voiceSource") == "kokoro"
        let resolvedVoiceID: String?
        if isKokoroSelected {
            resolvedVoiceID = appleVoiceMatchingKokoro(kokoroVoice: KokoroManager.shared.selectedVoice)
        } else {
            resolvedVoiceID = selectedVoice?.id
        }
        cachedVoiceID = resolvedVoiceID

        // If Kokoro neural engine is loaded, use it
        if isKokoroSelected && KokoroEngine.shared.isLoaded {
            let kokoroVoice = KokoroManager.shared.selectedVoice
            let voiceFilePath = KokoroManager.shared.voiceFilePath(for: kokoroVoice.id)
            let speed = speakingRate / AVSpeechUtteranceDefaultSpeechRate
            let capturedGeneration = generation
            let capturedSentences = sentences  // capture to avoid main actor access in task

            Task { @MainActor in
                guard self.generation == capturedGeneration else { return }
                if let result = await KokoroEngine.shared.synthesiseOrCached(
                    text: sentence.text, voice: kokoroVoice,
                    voiceFilePath: voiceFilePath, speed: speed,
                    index: sentIdx
                ) {
                    guard self.generation == capturedGeneration else { return }
                    self.kokoroPlayer.onWordChange = { [weak self] localIdx in
                        guard let self = self else { return }
                        let globalIdx = sentence.wordStartIndex + localIdx
                        self.currentWordIndex = min(globalIdx, sentence.wordEndIndex)
                        self.onWordChange?(self.currentWordIndex)
                    }
                    // Capture everything needed for onFinished — no main actor access inside
                    let gen = capturedGeneration
                    let nextIdx = sentIdx + 1
                    self.kokoroPlayer.onFinished = { [weak self] in
                        guard let self = self else { return }
                        Task { @MainActor in
                            guard self.state == .playing,
                                  self.generation == gen else { return }
                            if nextIdx < self.sentences.count {
                                self.playhead = nextIdx
                                self.currentSentenceIndex = nextIdx
                                self.currentWordIndex = self.sentences[nextIdx].wordStartIndex
                                self.speakAt(nextIdx)
                            } else {
                                self.state = .idle
                            }
                        }
                    }
                    self.kokoroPlayer.play(result: result)
                    // Pre-synthesise next sentence while current plays
                    if nextIdx < capturedSentences.count {
                        let nextText = capturedSentences[nextIdx].text
                        Task.detached(priority: .userInitiated) {
                            await KokoroEngine.shared.preSynthesise(
                                text: nextText, voice: kokoroVoice,
                                voiceFilePath: voiceFilePath, speed: speed,
                                index: nextIdx
                            )
                        }
                    }
                } else {
                    // Synthesis failed — fall back to Apple
                    guard self.generation == capturedGeneration else { return }
                    self.speakWithApple(sentIdx: sentIdx, sentence: sentence, voiceID: resolvedVoiceID)
                }
            }
            return
        }

        var instruction = SpeechEngine.analyseContext(
            text: sentence.text,
            baseRate:  speakingRate,
            basePitch: pitchMultiplier,
            voiceID:   resolvedVoiceID
        )
        instruction.sentenceIndex = sentIdx
        instruction.generation    = generation

        let base = SpeechEngine.makeUtterance(for: instruction)
        let utt  = StampedUtterance(string: sentence.text)
        utt.generation      = generation
        utt.sentenceIndex   = sentIdx
        utt.rate            = base.rate
        utt.pitchMultiplier = base.pitchMultiplier
        utt.voice           = base.voice
        synth.speak(utt)
    }

    private func speakChunk(from wordIdx: Int) {
        guard wordIdx < words.count else { state = .idle; return }
        let end  = min(wordIdx + 25, words.count)
        let text = words[wordIdx..<end].joined(separator: " ")
        let utt  = StampedUtterance(string: text)
        utt.generation      = generation
        utt.sentenceIndex   = -1
        utt.rate            = speakingRate
        utt.pitchMultiplier = pitchMultiplier
        // Use cached voice ID — avoids main-actor isolation in delegate context
        SpeechEngine.applyVoice(to: utt, voiceID: cachedVoiceID)
        synth.speak(utt)
    }

    // Voice is now applied by SpeechEngine.makeUtterance() above

    // MARK: - Delegate

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           willSpeakRangeOfSpeechString charRange: NSRange,
                           utterance: AVSpeechUtterance) {
        guard let stamped = utterance as? StampedUtterance,
              stamped.generation == generation,
              stamped.sentenceIndex == currentSentenceIndex,
              !sentences.isEmpty,
              stamped.sentenceIndex >= 0,
              stamped.sentenceIndex < sentences.count else { return }

        let sentence = sentences[stamped.sentenceIndex]

        // APPROACH: walk sentence.text word-by-word using the same
        // enumerateSubstrings(.byWords) the tokenizer used, and find
        // which word's character range contains charRange.location.
        //
        // This avoids ALL drift from:
        // - contractions ("I've" → 1 TTS word vs 2 tokenizer words)
        // - punctuation callbacks (charRange fires for "," which isn't a word)
        // - inline tag joins in EPUB ("word</em>word" → "word word" after fix)
        //
        // By matching on character position in the sentence string directly,
        // we find the word index the TTS is actually at, not an approximation.

        let sentText = sentence.text
        let targetLoc = charRange.location  // UTF-16 offset of currently spoken token

        var foundOffset: Int? = nil
        var wordIdx = 0

        sentText.enumerateSubstrings(in: sentText.startIndex..., options: [.byWords]) { _, range, _, stop in
            let nsRange = NSRange(range, in: sentText)
            // Check if the current TTS token location falls within this word's range
            // Use a small tolerance: TTS charRange.location may point to start of word
            // or just inside it depending on preceding punctuation
            if nsRange.location <= targetLoc && targetLoc < nsRange.location + nsRange.length {
                foundOffset = wordIdx
                stop = true
            }
            // Also catch: TTS is past the end of this word but before next
            // (i.e. speaking punctuation after this word)
            if nsRange.location > targetLoc && foundOffset == nil {
                foundOffset = max(0, wordIdx - 1)
                stop = true
            }
            wordIdx += 1
        }

        let offset = foundOffset ?? wordIdx  // if past all words, use last
        let global = min(sentence.wordStartIndex + offset, sentence.wordEndIndex)

        if global != currentWordIndex {
            currentWordIndex = global
            onWordChange?(global)
            updateNowPlayingProgress()
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didFinish utterance: AVSpeechUtterance) {
        // THE KEY GUARD: ignore any utterance not from current generation
        guard let stamped = utterance as? StampedUtterance,
              stamped.generation == generation else { return }

        guard state == .playing else { return }

        if sentences.isEmpty {
            let next = currentWordIndex + 25
            if next < words.count {
                currentWordIndex = next
                speakChunk(from: next)
            } else {
                state = .idle
            }
        } else {
            playhead = stamped.sentenceIndex + 1
            if playhead < sentences.count {
                // Sync published index before speaking
                currentSentenceIndex = playhead
                currentWordIndex     = sentences[playhead].wordStartIndex
                DispatchQueue.main.async { self.speakAt(self.playhead) }
            } else {
                state = .idle
            }
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didPause utterance: AVSpeechUtterance) {
        // AVSpeechSynthesizer calls delegates on main thread — set state directly
        state = .paused
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didContinue utterance: AVSpeechUtterance) {
        state = .playing
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didCancel utterance: AVSpeechUtterance) {
        // Intentional — no action
    }

    // MARK: - Helpers

    private func sentenceFor(word: Int) -> Int {
        guard !sentences.isEmpty else { return 0 }
        var lo = 0, hi = sentences.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let s   = sentences[mid]
            if      word < s.wordStartIndex { hi = mid - 1 }
            else if word > s.wordEndIndex   { lo = mid + 1 }
            else                            { return mid   }
        }
        return max(0, min(lo, sentences.count - 1))
    }

    private func checkChapter(wordIndex: Int) {
        guard chapters.count > 1 else { return }
        for (i, ch) in chapters.enumerated() {
            let next = i + 1 < chapters.count ? chapters[i + 1].wordIndex : Int.max
            if wordIndex >= ch.wordIndex && wordIndex < next && i != currentChapterIndex {
                currentChapterIndex = i
                onChapterEnd?(i)
                DispatchQueue.global(qos: .userInteractive).async {
                    AudioServicesPlaySystemSound(1057)
                }
                return
            }
        }
    }

    // MARK: - Per-doc prefs

    func savePreferencesToDocument(_ doc: inout ReadingDocument) {
        doc.preferredVoiceID = selectedVoice?.id
        doc.preferredPitch   = pitchMultiplier
        doc.preferredRate    = speakingRate
    }

    func handleSiriResume() {
        DispatchQueue.main.async { if self.state != .playing { self.play() } }
    }

    // MARK: - Now Playing

    private func updateNowPlaying() {
        var info: [String: Any] = [
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(currentWordIndex),
            MPMediaItemPropertyPlaybackDuration:        Double(max(1, docTotal)),
            MPNowPlayingInfoPropertyPlaybackRate:        1.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
        ]
        if let img = UIImage(named: "AppIcon") {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updateNowPlayingProgress() {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(currentWordIndex)
        info[MPNowPlayingInfoPropertyPlaybackRate] = 1.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Remote Controls

    private func setupRemoteControls() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.play() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async {
                if self?.state == .playing { self?.pause() } else { self?.play() }
            }; return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.nextSentence() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.prevSentence() }; return .success }
        c.skipForwardCommand.preferredIntervals  = [30]
        c.skipForwardCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.skipForward(words: 60) }; return .success }
        c.skipBackwardCommand.preferredIntervals = [10]
        c.skipBackwardCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.skipBackward(words: 20) }; return .success }
    }

    // MARK: - Bluetooth

    private func setupRouteObserver() {
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let raw    = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
            switch reason {
            case .oldDeviceUnavailable:
                if self.state == .playing {
                    self.wasPlayingBeforeDisconnect = true
                    DispatchQueue.main.async { self.pause() }
                }
            case .newDeviceAvailable:
                if self.wasPlayingBeforeDisconnect {
                    self.wasPlayingBeforeDisconnect = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.play() }
                }
            default: break
            }
        }
    }

    // MARK: - Siri

    private func donateSiriActivity() {
        let a = NSUserActivity(activityType: "com.speakflow.resumereading")
        a.title                   = "Resume Reading"
        a.isEligibleForSearch     = true
        a.isEligibleForPrediction = true
        a.persistentIdentifier    = NSUserActivityPersistentIdentifier("com.speakflow.resumereading")
        a.suggestedInvocationPhrase = "Resume SpeakFlow"
        a.becomeCurrent()
    }

    // Extracted Apple TTS path — voiceID can be Kokoro-mapped Apple voice
    private func speakWithApple(sentIdx: Int, sentence: Sentence, voiceID: String? = nil) {
        let vid = voiceID ?? selectedVoice?.id
        var instruction = SpeechEngine.analyseContext(
            text: sentence.text,
            baseRate:  speakingRate,
            basePitch: pitchMultiplier,
            voiceID:   vid
        )
        instruction.sentenceIndex = sentIdx
        instruction.generation    = generation
        let base = SpeechEngine.makeUtterance(for: instruction)
        let utt  = StampedUtterance(string: sentence.text)
        utt.generation      = generation
        utt.sentenceIndex   = sentIdx
        utt.rate            = base.rate
        utt.pitchMultiplier = base.pitchMultiplier
        utt.voice           = base.voice
        synth.speak(utt)
    }

    // MARK: - Kokoro voice mapping
    // Maps selected Kokoro voice to closest Apple voice by gender/accent.
    // Temporary until ONNX runtime is linked — replaces with KokoroEngine call.
    private func appleVoiceMatchingKokoro(kokoroVoice: KokoroVoice) -> String? {
        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") }

        // Match by gender (name heuristic) and accent (language code)
        let wantsBritish = kokoroVoice.accent == "British"
        let wantsFemale  = kokoroVoice.gender == "Female"
        let langPrefix   = wantsBritish ? "en-GB" : "en-US"

        // Try Premium first, then Enhanced, then any
        for quality: AVSpeechSynthesisVoiceQuality in [.premium, .enhanced, .default] {
            let candidates = voices.filter {
                $0.quality == quality && $0.language.hasPrefix(langPrefix)
            }
            if let match = candidates.first(where: { v in
                let nameLower = v.name.lowercased()
                return wantsFemale
                    ? ["zoe","ava","samantha","victoria","kate","serena","moira","fiona"].contains(where: { nameLower.contains($0) })
                    : ["evan","daniel","rishi","alex","fred","tom","aaron","nicky"].contains(where: { nameLower.contains($0) })
            }) ?? candidates.first {
                return match.identifier
            }
        }
        // Final fallback: best available
        return SpeechEngine.bestAvailableVoice()?.identifier
    }

    deinit {
        if let o = routeObserver { NotificationCenter.default.removeObserver(o) }
    }
}
