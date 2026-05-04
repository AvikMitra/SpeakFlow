import Foundation
import AVFoundation
import MediaPlayer
import Combine

// MARK: - Voice option model

struct VoiceOption: Identifiable, Hashable {
    let id: String          // AVSpeechSynthesisVoice identifier
    let name: String
    let language: String
    let quality: String
    let isEnhanced: Bool    // "Neural" / Enhanced quality

    init(voice: AVSpeechSynthesisVoice) {
        self.id = voice.identifier
        self.name = voice.name
        self.language = voice.language
        self.isEnhanced = voice.quality == .enhanced || voice.quality == .premium
        self.quality = voice.quality == .premium ? "Premium" : voice.quality == .enhanced ? "Enhanced" : "Standard"
    }
}

// MARK: - Player State

enum PlayerState {
    case idle, playing, paused, loading
}

// MARK: - AudioPlayerService

class AudioPlayerService: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {

    @Published var state: PlayerState = .idle
    @Published var currentWordIndex: Int = 0
    @Published var speakingRate: Float = 0.52       // AVSpeechUtteranceDefaultSpeechRate ~0.5
    @Published var selectedVoice: VoiceOption?
    @Published var availableVoices: [VoiceOption] = []
    @Published var currentDocumentID: UUID?

    private let synthesizer = AVSpeechSynthesizer()
    private var words: [String] = []
    private var currentChunkStart: Int = 0
    private var chunkSize = 25    // Speak N words per utterance for smooth highlighting

    var onWordChange: ((Int) -> Void)?   // Called each time a new word is spoken

    override init() {
        super.init()
        synthesizer.delegate = self
        loadVoices()
        setupRemoteControls()
    }

    // MARK: - Voice Loading

    func loadVoices() {
        let all = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") }
            .map { VoiceOption(voice: $0) }
            .sorted { ($0.isEnhanced ? 0 : 1) < ($1.isEnhanced ? 0 : 1) }

        DispatchQueue.main.async {
            self.availableVoices = all
            // Prefer enhanced English voice
            self.selectedVoice = all.first(where: { $0.isEnhanced }) ?? all.first
        }
    }

    // MARK: - Playback Control

    func load(document: ReadingDocument, startAt index: Int = 0) {
        stop()
        words = document.words
        currentDocumentID = document.id
        currentWordIndex = index
        currentChunkStart = index

        updateNowPlaying(title: document.title, author: document.author, wordIndex: index, total: document.words.count)
    }

    func play() {
        guard !words.isEmpty else { return }
        if synthesizer.isPaused {
            synthesizer.continueSpeaking()
            state = .playing
            return
        }
        state = .playing
        speakChunk(from: currentWordIndex)
    }

    func pause() {
        synthesizer.pauseSpeaking(at: .word)
        state = .paused
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        state = .idle
        words = []
        currentWordIndex = 0
    }

    func seek(to wordIndex: Int) {
        let wasPlaying = state == .playing
        synthesizer.stopSpeaking(at: .immediate)
        currentWordIndex = max(0, min(wordIndex, words.count - 1))
        currentChunkStart = currentWordIndex
        if wasPlaying { speakChunk(from: currentWordIndex) }
    }

    func skipForward(words count: Int = 10) { seek(to: currentWordIndex + count) }
    func skipBackward(words count: Int = 10) { seek(to: currentWordIndex - count) }

    // MARK: - Chunk-based TTS (for word highlighting)

    private func speakChunk(from startIndex: Int) {
        guard startIndex < words.count else {
            state = .idle
            return
        }

        let endIndex = min(startIndex + chunkSize, words.count)
        let chunk = words[startIndex..<endIndex].joined(separator: " ")
        currentChunkStart = startIndex

        let utterance = AVSpeechUtterance(string: chunk)
        utterance.rate = speakingRate

        if let voiceID = selectedVoice?.id,
           let voice = AVSpeechSynthesisVoice(identifier: voiceID) {
            utterance.voice = voice
        } else if let voice = AVSpeechSynthesisVoice(language: "en-US") {
            utterance.voice = voice
        }

        utterance.pitchMultiplier = 1.0
        utterance.postUtteranceDelay = 0.05

        synthesizer.speak(utterance)
    }

    // MARK: - AVSpeechSynthesizerDelegate

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           willSpeakRangeOfSpeechString characterRange: NSRange,
                           utterance: AVSpeechUtterance) {
        // Map character range → word index
        let spokenSoFar = (utterance.speechString as NSString).substring(to: characterRange.location)
        let spokenWordCount = spokenSoFar.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }.count
        let wordIdx = currentChunkStart + max(0, spokenWordCount - 1)

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.currentWordIndex = wordIdx
            self.onWordChange?(wordIdx)
            self.updateNowPlayingProgress(wordIndex: wordIdx, total: self.words.count)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let nextStart = currentChunkStart + chunkSize
        if nextStart < words.count && state == .playing {
            speakChunk(from: nextStart)
        } else if nextStart >= words.count {
            DispatchQueue.main.async { self.state = .idle }
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.state = .paused }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.state = .playing }
    }

    // MARK: - Speed

    func setRate(_ rate: Float) {
        speakingRate = rate
        // If playing, restart current chunk with new rate
        if state == .playing {
            let idx = currentWordIndex
            synthesizer.stopSpeaking(at: .immediate)
            speakChunk(from: idx)
        }
    }

    var displayRate: String {
        let multiplier = speakingRate / AVSpeechUtteranceDefaultSpeechRate
        return String(format: "%.1fx", multiplier)
    }

    // MARK: - Now Playing / Lock Screen

    private func setupRemoteControls() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            self?.play(); return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause(); return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            if self?.state == .playing { self?.pause() } else { self?.play() }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: 30)]
        center.skipForwardCommand.addTarget { [weak self] _ in
            self?.skipForward(words: 60); return .success
        }
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: 10)]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            self?.skipBackward(words: 20); return .success
        }
    }

    private func updateNowPlaying(title: String, author: String, wordIndex: Int, total: Int) {
        var info = [String: Any]()
        info[MPMediaItemPropertyTitle] = title
        info[MPMediaItemPropertyArtist] = author
        info[MPMediaItemPropertyMediaType] = MPMediaType.anyAudio.rawValue
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(wordIndex)
        info[MPMediaItemPropertyPlaybackDuration] = Double(total)
        info[MPNowPlayingInfoPropertyPlaybackRate] = state == .playing ? 1.0 : 0.0
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0

        // App icon as artwork
        if let img = UIImage(named: "AppIcon") {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updateNowPlayingProgress(wordIndex: Int, total: Int) {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(wordIndex)
        info[MPMediaItemPropertyPlaybackDuration] = Double(total)
        info[MPNowPlayingInfoPropertyPlaybackRate] = 1.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
