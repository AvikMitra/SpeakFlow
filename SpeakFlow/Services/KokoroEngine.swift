// KokoroEngine.swift
// Full Kokoro-82M ONNX inference pipeline for iOS.
// Pipeline: English text → G2P (CMU dict) → IPA phonemes → token IDs → ONNX → PCM audio

import Foundation
import AVFoundation
import Combine
import OnnxRuntimeBindings
import ZIPFoundation
import MisakiSwift

// MARK: - Kokoro synthesis result

struct KokoroResult {
    let pcmBuffer: AVAudioPCMBuffer
    let wordTimestamps: [KokoroWordTimestamp]
}

struct KokoroWordTimestamp {
    let wordIndex: Int
    let timeOffset: TimeInterval
}

// MARK: - Kokoro Engine

final class KokoroEngine {

    static let shared = KokoroEngine()

    private let sampleRate: Double = 24000
    private let styleDim = 256
    // Use nonisolated(unsafe) for model state — only written once during load,
    // always read after load completes. Safe because writes happen before any reads.
    nonisolated(unsafe) private var _isLoaded = false
    nonisolated(unsafe) private var _ortEnv: ORTEnv? = nil
    nonisolated(unsafe) private var _ortSession: ORTSession? = nil
    nonisolated var isLoaded: Bool { _isLoaded }

    private init() {}

    // MARK: - Load model

    nonisolated func loadModelSync(modelPath: String) {
        guard !_isLoaded else { return }
        guard FileManager.default.fileExists(atPath: modelPath) else {
            print("[KokoroEngine] Model file not found at \(modelPath)")
            return
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: modelPath)
        let fileSize = attrs?[.size] as? Int ?? 0
        guard fileSize > 1_000_000 else {
            print("[KokoroEngine] ❌ Only \(fileSize) bytes — Git LFS pointer, not real model.")
            return
        }
        do {
            let env     = try ORTEnv(loggingLevel: .warning)
            let options = try ORTSessionOptions()
            try options.setIntraOpNumThreads(4)
            try options.setGraphOptimizationLevel(.all)
            let session = try ORTSession(env: env, modelPath: modelPath, sessionOptions: options)
            _ortEnv     = env
            _ortSession = session
            _isLoaded   = true
            print("[KokoroEngine] ✅ Model loaded")
        } catch {
            print("[KokoroEngine] ❌ Load error: \(error)")
        }
    }

    @MainActor func loadIfNeeded() async {
        guard !_isLoaded else { return }
        let path = KokoroManager.shared.modelFilePath.path
        let engine = self
        await Task.detached(priority: .userInitiated) {
            engine.loadModelSync(modelPath: path)
        }.value
    }

    // MARK: - Synthesise

    // Cancel token for in-flight synthesis
    private var currentSynthTask: Task<KokoroResult?, Never>?

    // Cache for pre-synthesised audio results
    private var preCache: [Int: KokoroResult] = [:]
    private var preCacheTask: Task<Void, Never>? = nil
    // Cache for pre-computed phonemes (avoids MisakiSwift neural inference per sentence)
    nonisolated(unsafe) private var phonemeCache: [Int: String] = [:]

    /// Pre-compute phonemes for all sentences in the document.
    /// Call this when Kokoro is selected and model is loaded.
    /// Eliminates MisakiSwift inference delay from the real-time path.
    func precomputePhonemes(sentences: [(index: Int, text: String, british: Bool)]) {
        Task.detached(priority: .background) {
            for s in sentences {
                guard self.phonemeCache[s.index] == nil else { continue }
                let phonemes = KokoroG2P.phonemize(s.text, british: s.british)
                self.phonemeCache[s.index] = phonemes
            }
        }
    }

    func cancelCurrentSynthesis() {
        currentSynthTask?.cancel()
        currentSynthTask = nil
        preCacheTask?.cancel()
        preCacheTask = nil
        preCache.removeAll()
    }

    /// Pre-synthesise a sentence and cache by index.
    /// Called while current sentence is playing to eliminate pause.
    func preSynthesise(text: String, voice: KokoroVoice,
                       voiceFilePath: URL, speed: Float, index: Int) async {
        guard preCache[index] == nil else { return }
        if let result = await synthesise(text: text, voice: voice,
                                          voiceFilePath: voiceFilePath, speed: speed) {
            preCache[index] = result
        }
    }

    /// Retrieve and remove a cached result, or synthesise on demand.
    func synthesiseOrCached(text: String, voice: KokoroVoice,
                             voiceFilePath: URL, speed: Float,
                             index: Int) async -> KokoroResult? {
        if let cached = preCache.removeValue(forKey: index) {
            return cached
        }
        return await synthesise(text: text, voice: voice,
                                 voiceFilePath: voiceFilePath, speed: speed)
    }

    func synthesise(text: String, voice: KokoroVoice,
                    voiceFilePath: URL, speed: Float = 1.0,
                    precomputedPhonemes: String? = nil) async -> KokoroResult? {
        guard _isLoaded, let session = _ortSession else {
            print("[KokoroEngine] Not loaded"); return nil
        }
        guard FileManager.default.fileExists(atPath: voiceFilePath.path) else {
            print("[KokoroEngine] Voice file not found at \(voiceFilePath.path)"); return nil
        }

        return await Task.detached(priority: .userInitiated) { () -> KokoroResult? in
            let phonemes = precomputedPhonemes ?? KokoroG2P.phonemize(text, british: voice.accent == "British")
            let tokens   = KokoroTokenizer.tokenize(phonemes)
            guard !tokens.isEmpty else { return nil }
            let padded = [0] + tokens.prefix(510) + [0]

            guard let styleVec = self.loadStyleVector(numTokens: tokens.count,
                                                       voicesPath: voiceFilePath,
                                                       voiceID: voice.id) else {
                print("[KokoroEngine] Style vector load failed"); return nil
            }

            do {
                let seqLen = padded.count
                var tokenInts = padded.map { Int64($0) }
                let tokenData = Data(bytes: &tokenInts, count: tokenInts.count * 8)
                let inputTensor = try ORTValue(
                    tensorData: NSMutableData(data: tokenData),
                    elementType: .int64,
                    shape: [1, NSNumber(value: seqLen)]
                )
                var styleArr = styleVec
                let styleData = Data(bytes: &styleArr, count: styleArr.count * 4)
                let styleTensor = try ORTValue(
                    tensorData: NSMutableData(data: styleData),
                    elementType: .float,
                    shape: [1, NSNumber(value: self.styleDim)]
                )
                var speedArr: [Float] = [speed]
                let speedData = Data(bytes: &speedArr, count: 4)
                let speedTensor = try ORTValue(
                    tensorData: NSMutableData(data: speedData),
                    elementType: .float,
                    shape: [1]
                )
                let outputs = try session.run(
                    withInputs: ["tokens": inputTensor, "style": styleTensor, "speed": speedTensor],
                    outputNames: ["audio"],
                    runOptions: nil
                )
                // Optimized model outputs 'audio', original outputs 'waveform'
                guard let waveformValue = outputs["audio"] ?? outputs["waveform"] else {
                    print("[KokoroEngine] No audio output found. Available: \(outputs.keys)")
                    return nil
                }
                let waveformData = try waveformValue.tensorData() as Data
                let floatCount   = waveformData.count / 4
                var samples = [Float](repeating: 0, count: floatCount)
                _ = samples.withUnsafeMutableBytes { waveformData.copyBytes(to: $0) }

                guard let format = AVAudioFormat(
                    commonFormat: .pcmFormatFloat32,
                    sampleRate: self.sampleRate, channels: 1, interleaved: false),
                      let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                                    frameCapacity: AVAudioFrameCount(floatCount))
                else { return nil }
                buffer.frameLength = AVAudioFrameCount(floatCount)
                let channelData = buffer.floatChannelData![0]
                for i in 0..<floatCount { channelData[i] = samples[i] }

                let timestamps = self.estimateWordTimestamps(
                    tokens: tokens, phonemes: phonemes,
                    totalSamples: floatCount, sampleRate: self.sampleRate
                )
                return KokoroResult(pcmBuffer: buffer, wordTimestamps: timestamps)
            } catch {
                print("[KokoroEngine] Inference error: \(error)"); return nil
            }
        }.value
    }

    // MARK: - Style vector loading
    // voices.bin is an NPZ file (zip of .npy arrays), one per voice.
    // Each voice array has shape (N, 1, 256) where N = number of style vectors.
    // Style index = min(numTokens, N-1), giving context-appropriate prosody.

    nonisolated func loadStyleVector(numTokens: Int, voicesPath: URL, voiceID: String) -> [Float]? {
        // NPZ is a zip file — extract the voice's .npy entry
        let archive: Archive
        do { archive = try Archive(url: voicesPath, accessMode: .read) }
        catch {
            print("[KokoroEngine] Cannot open voices.bin: \(error)")
            return nil
        }

        // NPZ entries are named "voiceID.npy"
        let entryName = "\(voiceID).npy"
        guard let entry = archive[entryName] else {
            // Try without suffix variants
            print("[KokoroEngine] Voice \(voiceID) not found in voices.bin")
            // List available voices
            for e in archive { print("  Available:", e.path) }
            return nil
        }

        // Read the .npy file data
        var npyData = Data()
        _ = try? archive.extract(entry, consumer: { npyData.append($0) })
        guard !npyData.isEmpty else { return nil }

        // Parse numpy .npy format:
        // Magic: NUMPY (6 bytes)
        // Major/minor version: 2 bytes
        // Header length: 2 bytes (little-endian for v1) or 4 bytes (v2)
        // Header: python dict string describing shape/dtype/order
        // Data: raw float32 little-endian

        guard npyData.count > 10 else { return nil }
        let magic: [UInt8] = [0x93, 0x4E, 0x55, 0x4D, 0x50, 0x59]
        let header = npyData.prefix(6)
        guard Array(header) == magic else {
            print("[KokoroEngine] Not a valid .npy file")
            return nil
        }

        let majorVersion = npyData[6]
        let headerLen: Int
        if majorVersion == 1 {
            headerLen = Int(npyData[8]) | (Int(npyData[9]) << 8)
        } else {
            headerLen = Int(npyData[8]) | (Int(npyData[9]) << 8) |
                        (Int(npyData[10]) << 16) | (Int(npyData[11]) << 24)
        }
        let dataOffset = (majorVersion == 1 ? 10 : 12) + headerLen
        guard dataOffset < npyData.count else { return nil }

        // Parse shape from header string to find N (number of style vectors)
        let headerBytes = npyData[10..<(10 + headerLen)]
        let headerStr = String(bytes: headerBytes, encoding: .utf8) ?? ""

        // Extract shape tuple e.g. "(100, 1, 256)"
        var numStyles = 1
        if let shapeStart = headerStr.range(of: "'shape': ("),
           let shapeEnd = headerStr.range(of: ")", range: shapeStart.upperBound..<headerStr.endIndex) {
            let shapePart = String(headerStr[shapeStart.upperBound..<shapeEnd.lowerBound])
            let dims = shapePart.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if dims.count >= 1 { numStyles = dims[0] }
        }

        // Shape is (N, 1, 256) — each style vector is 1*256 floats = 1024 bytes
        let styleIdx     = min(max(0, numTokens), numStyles - 1)
        let floatsPerVec = 1 * styleDim  // 1 * 256
        let bytesPerVec  = floatsPerVec * 4  // 1024 bytes
        let byteOffset   = dataOffset + styleIdx * bytesPerVec

        guard byteOffset + bytesPerVec <= npyData.count else { return nil }

        let slice = npyData[byteOffset..<(byteOffset + bytesPerVec)]
        return slice.withUnsafeBytes { ptr in
            Array(ptr.bindMemory(to: Float.self))
        }
    }

    // MARK: - Word timestamp estimation
    // Distributes timestamps proportionally across tokens
    // until we have the ONNX duration output wired up

    nonisolated private func estimateWordTimestamps(tokens: [Int], phonemes: String,
                                         totalSamples: Int,
                                         sampleRate: Double) -> [KokoroWordTimestamp] {
        guard !tokens.isEmpty, totalSamples > 0 else { return [] }
        let totalDuration = Double(totalSamples) / sampleRate
        let phonemeWords  = phonemes.components(separatedBy: " ")
        var timestamps: [KokoroWordTimestamp] = []
        let timePerWord = totalDuration / Double(max(1, phonemeWords.count))
        for (i, _) in phonemeWords.enumerated() {
            timestamps.append(KokoroWordTimestamp(
                wordIndex: i,
                timeOffset: Double(i) * timePerWord
            ))
        }
        return timestamps
    }
}

// MARK: - Kokoro G2P
// Uses MisakiSwift — the exact G2P library Kokoro was trained with.
// Handles all English words correctly including stress, contractions,
// numbers, abbreviations, and out-of-vocabulary words via neural fallback.

final class KokoroG2P {

    // Shared instance — EnglishG2P is expensive to initialize
    nonisolated(unsafe) private static let g2pUS = EnglishG2P(british: false)
    nonisolated(unsafe) private static let g2pUK = EnglishG2P(british: true)

    nonisolated static func phonemize(_ text: String, british: Bool = false) -> String {
        let g2p = british ? g2pUK : g2pUS
        let (phonemes, _) = g2p.phonemize(text: text)
        return phonemes
    }
}


// MARK: - Kokoro Tokenizer
// Maps IPA phoneme strings to Kokoro token IDs.
// Vocabulary from hexgrad/Kokoro-82M config.json

final class KokoroTokenizer {

    // Phoneme → token ID mapping
    // SOURCE: hexgrad/Kokoro-82M config.json vocab field — exact
    nonisolated static let vocab: [String: Int] = [
        ";": 1, ":": 2, ",": 3, ".": 4, "!": 5, "?": 6,
        " ": 16,
        // IPA vowels (keys are literal IPA unicode chars)
        "a": 43, "e": 47, "i": 51, "o": 57, "u": 63,
        "ɑ": 69, "ɐ": 70, "ɒ": 71, "æ": 72, "ɔ": 76,
        "ə": 83, "ɚ": 85, "ɛ": 86, "ɜ": 87,
        "ɨ": 101, "ɪ": 102, "ø": 116, "œ": 120,
        "ʊ": 135, "ʌ": 138, "ɤ": 140, "ᵋ": 177,
        // IPA consonants
        "b": 44, "c": 45, "d": 46, "f": 48, "h": 50,
        "j": 52, "k": 53, "l": 54, "m": 55, "n": 56,
        "p": 58, "q": 59, "r": 60, "s": 61, "t": 62,
        "v": 64, "w": 65, "x": 66, "y": 67, "z": 68,
        "ɡ": 92, "ŋ": 112, "ɳ": 113, "ɲ": 114, "ɴ": 115,
        "ɹ": 123, "ɾ": 125, "ɻ": 126, "ʁ": 128, "ɽ": 129,
        "ʂ": 130, "ʃ": 131, "ʈ": 132, "ʧ": 133,
        "ʋ": 136, "ɣ": 139, "χ": 142, "ʎ": 143, "ʒ": 147,
        "ʔ": 148, "ð": 81, "θ": 119, "ɸ": 118, "β": 75,
        "ç": 78, "ɕ": 77, "ʤ": 82, "ʝ": 103,
        "ɥ": 99, "ɯ": 110, "ɰ": 111,
        // Suprasegmentals
        "ˈ": 156, "ˌ": 157, "ː": 158, "ʰ": 162, "ʲ": 164,
    ]


    nonisolated static func tokenize(_ phonemeString: String) -> [Int] {
        var tokens: [Int] = []
        let chars = Array(phonemeString.unicodeScalars)
        var i = 0
        while i < chars.count {
            // Try 3-char sequences first (e.g. "tʃ" where ʃ is multi-byte)
            // Then 2-char, then 1-char
            var matched = false
            for len in [3, 2, 1] {
                guard i + len <= chars.count else { continue }
                let slice = String(String.UnicodeScalarView(chars[i..<(i+len)]))
                if let id = vocab[slice] {
                    tokens.append(id)
                    i += len
                    matched = true
                    break
                }
            }
            if !matched { i += 1 } // skip unknown char
        }
        return tokens
    }
}

// MARK: - Kokoro Player
// Plays KokoroResult PCM audio via AVAudioEngine and fires word index
// updates at exact timestamps via a DispatchSourceTimer.

final class KokoroPlayer {

    var onWordChange: ((Int) -> Void)?
    var onFinished:   (() -> Void)?

    private var audioEngine = AVAudioEngine()
    private var playerNode  = AVAudioPlayerNode()
    private var timer:        DispatchSourceTimer?
    private var startTime:    Date?
    private var timestamps:   [KokoroWordTimestamp] = []

    func play(result: KokoroResult) {
        stop()
        timestamps = result.wordTimestamps

        audioEngine = AVAudioEngine()
        playerNode  = AVAudioPlayerNode()
        audioEngine.attach(playerNode)
        audioEngine.connect(playerNode, to: audioEngine.mainMixerNode,
                            format: result.pcmBuffer.format)

        try? audioEngine.start()
        playerNode.scheduleBuffer(result.pcmBuffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async { self?.onFinished?() }
        }
        playerNode.play()
        startTime = Date()
        startTimestampTimer()
    }

    func pause() {
        playerNode.pause()
        timer?.suspend()
    }

    func resume() {
        playerNode.play()
        timer?.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        playerNode.stop()
        audioEngine.stop()
    }

    private func startTimestampTimer() {
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now(), repeating: .milliseconds(16))
        t.setEventHandler { [weak self] in
            guard let self = self, let start = self.startTime else { return }
            let elapsed = Date().timeIntervalSince(start)
            var current = self.timestamps.first
            for ts in self.timestamps {
                if ts.timeOffset <= elapsed { current = ts } else { break }
            }
            if let c = current { self.onWordChange?(c.wordIndex) }
        }
        t.resume()
        timer = t
    }
}
