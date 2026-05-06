// SpeechEngine.swift
// Isolated speaking module. AudioPlayerService delegates ALL utterance
// construction here — it never touches AVSpeechUtterance directly.
//
// To improve voice quality later, only change this file.
// To swap in ElevenLabs/OpenAI TTS, replace speak() with an async call here.

import Foundation
import AVFoundation
import NaturalLanguage

// MARK: - Speech Instruction
// What AudioPlayerService tells SpeechEngine to speak.
// Carries the semantic context so SpeechEngine can apply prosody.

struct SpeechInstruction {
    var text: String
    var baseRate: Float         // user's chosen rate
    var basePitch: Float        // user's chosen pitch
    var voiceID: String?        // user's chosen voice ID
    var sentenceIndex: Int
    var generation: Int

    // Semantic context — detected by analyseContext()
    var context: SpeechContext = .prose
}

enum SpeechContext {
    case prose          // normal narration
    case dialogue       // direct speech in quotes
    case heading        // chapter/section title
    case shortPhrase    // 1-4 words (emphatic pause after)
    case longSentence   // 40+ words (slight slowdown)
    case question       // ends with ?
    case exclamation    // ends with !
    case innerThought   // em-dash or italics style
}

// MARK: - Speech Engine

final class SpeechEngine {

    // MARK: - Context detection
    // Reads the text and returns the most appropriate SpeechContext.
    // Called once per sentence in speakAt() — lightweight, rule-based.

    static func analyseContext(text: String, baseRate: Float, basePitch: Float,
                               voiceID: String?) -> SpeechInstruction {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let words   = trimmed.split(separator: " ").count
        var ctx: SpeechContext = .prose

        // Order matters — most specific first
        if isHeading(trimmed) {
            ctx = .heading
        } else if isDialogue(trimmed) {
            ctx = .dialogue
        } else if trimmed.hasSuffix("?") {
            ctx = .question
        } else if trimmed.hasSuffix("!") {
            ctx = .exclamation
        } else if words <= 5 && words >= 1 {
            ctx = .shortPhrase
        } else if words >= 42 {
            ctx = .longSentence
        } else if hasInnerThoughtMarkers(trimmed) {
            ctx = .innerThought
        }

        return SpeechInstruction(
            text: trimmed, baseRate: baseRate, basePitch: basePitch,
            voiceID: voiceID, sentenceIndex: -1, generation: -1,
            context: ctx
        )
    }

    // MARK: - Utterance construction
    // Takes a SpeechInstruction and returns a fully configured utterance.
    // This is the ONLY place rate/pitch/pause is set.

    static func makeUtterance(for instruction: SpeechInstruction) -> AVSpeechUtterance {
        let utt = AVSpeechUtterance(string: instruction.text)

        let (rate, pitch) = prosody(for: instruction)
        utt.rate             = min(AVSpeechUtteranceMaximumSpeechRate,
                                   max(AVSpeechUtteranceMinimumSpeechRate, rate))
        utt.pitchMultiplier  = min(2.0, max(0.5, pitch))
        utt.postUtteranceDelay = 0  // never use postUtteranceDelay — causes double-didFinish

        applyVoice(to: utt, voiceID: instruction.voiceID)
        return utt
    }

    // MARK: - Prosody table
    // Returns (rate, pitch, pauseAfter) given the instruction context.
    // All values are relative to the user's base rate/pitch.

    private static func prosody(for instr: SpeechInstruction) -> (rate: Float, pitch: Float) {
        let r = instr.baseRate
        let p = instr.basePitch

        switch instr.context {
        case .prose:
            return (r, p)

        case .dialogue:
            // Slightly faster, natural conversational energy
            return (r * 1.04, p)

        case .heading:
            // Slower, more deliberate, slightly elevated pitch
            // Makes chapter transitions feel like a real audiobook
            return (r * 0.82, p * 1.08)

        case .shortPhrase:
            // Short sentences land harder when spoken slightly slower
            return (r * 0.90, p * 1.02)

        case .longSentence:
            // Long sentences benefit from a gentle slowdown to stay clear
            return (r * 0.96, p)

        case .question:
            // Slight pitch raise on questions (TTS does this somewhat naturally
            // but we reinforce it slightly)
            return (r, p * 1.03)

        case .exclamation:
            // Slight rate increase for exclamations
            return (r * 1.06, p * 1.02)

        case .innerThought:
            // Quieter, more contemplative
            return (r * 0.91, p * 0.94)
        }
    }

    // MARK: - Voice selection
    // Picks the best available voice matching the given ID.
    // Falls back through Premium → Enhanced → Standard → en-US.

    static func applyVoice(to utt: AVSpeechUtterance, voiceID: String?) {
        if let vid = voiceID, let v = AVSpeechSynthesisVoice(identifier: vid) {
            utt.voice = v; return
        }
        // Fallback: best available Premium/Enhanced voice
        if let best = bestAvailableVoice() {
            utt.voice = best; return
        }
        utt.voice = AVSpeechSynthesisVoice(language: "en-US")
    }

    static func bestAvailableVoice() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") }
        return voices.first(where: { $0.quality == .premium })
            ?? voices.first(where: { $0.quality == .enhanced })
            ?? voices.first(where: { $0.language == "en-US" })
            ?? voices.first
    }

    // MARK: - Text classifiers (private)

    private static func isHeading(_ text: String) -> Bool {
        let words = text.split(separator: " ")
        guard words.count >= 1, words.count <= 8 else { return false }
        let lower = text.lowercased()
        let kw = ["chapter","part","section","prologue","epilogue",
                  "introduction","preface","afterword","conclusion","interlude","book"]
        if kw.contains(where: { lower.hasPrefix($0) }) { return true }
        let letters = text.filter { $0.isLetter }
        return !letters.isEmpty && letters == letters.uppercased() && words.count <= 6
    }

    private static func isDialogue(_ text: String) -> Bool {
        let openQuotes  = ["\"", "\u{201C}", "\u{2018}"]
        let closeQuotes = ["\"", "\u{201D}", "\u{2019}"]
        let startsWithQ = openQuotes.contains(where:  { text.hasPrefix($0) })
        let endsWithQ   = closeQuotes.contains(where: { text.hasSuffix($0) || text.hasSuffix($0 + ",") })
        let qCount = text.filter { "\"\u{201C}\u{201D}\u{2018}\u{2019}".contains($0) }.count
        return (startsWithQ || endsWithQ) && qCount >= 2
    }

    private static func hasInnerThoughtMarkers(_ text: String) -> Bool {
        return text.hasPrefix("—") || text.hasPrefix("--")
            || text.hasPrefix("_") || text.contains("…")
    }
}
