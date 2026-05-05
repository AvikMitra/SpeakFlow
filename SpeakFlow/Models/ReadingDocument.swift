import Foundation
import SwiftUI

// MARK: - Document Type

enum DocumentType: String, Codable, CaseIterable {
    case pdf = "pdf", epub = "epub", docx = "docx", txt = "txt"

    var icon: String {
        switch self {
        case .pdf: return "doc.richtext.fill"
        case .epub: return "book.fill"
        case .docx: return "doc.fill"
        case .txt: return "doc.text.fill"
        }
    }
    var color: Color {
        switch self {
        case .pdf: return .red
        case .epub: return .blue
        case .docx: return Color(red: 0.18, green: 0.45, blue: 0.82)
        case .txt: return .gray
        }
    }
}

// MARK: - Chapter

struct Chapter: Identifiable, Codable, Sendable {
    let id: UUID
    var title: String
    var wordIndex: Int       // Word index where this chapter starts
    var sentenceIndex: Int   // Sentence index where this chapter starts

    nonisolated init(title: String, wordIndex: Int, sentenceIndex: Int) {
        self.id = UUID()
        self.title = title
        self.wordIndex = wordIndex
        self.sentenceIndex = sentenceIndex
    }
}

// MARK: - Sentence (the new TTS unit replacing word chunks)

struct Sentence: Codable, Sendable {
    var text: String
    var wordStartIndex: Int  // Global word index of first word in this sentence
    var wordEndIndex: Int    // Global word index of last word in this sentence
    var wordCount: Int { wordEndIndex - wordStartIndex + 1 }
}

// MARK: - Bookmark

struct ReadingBookmark: Identifiable, Codable {
    let id: UUID
    var wordIndex: Int
    var sentenceIndex: Int
    var note: String
    var createdAt: Date
    var pageContext: String

    init(wordIndex: Int, sentenceIndex: Int = 0, note: String = "", pageContext: String = "") {
        self.id = UUID()
        self.wordIndex = wordIndex
        self.sentenceIndex = sentenceIndex
        self.note = note
        self.createdAt = Date()
        self.pageContext = pageContext
    }
}

// MARK: - Reading Theme

enum ReadingTheme: String, Codable, CaseIterable {
    case dark       = "Dark"
    case oled       = "OLED Black"
    case sepia      = "Sepia"
    case paper      = "Paper White"

    var background: Color {
        switch self {
        case .dark:  return Color(hex: "#0F0F14")!
        case .oled:  return .black
        case .sepia: return Color(hex: "#F5ECD7")!
        case .paper: return Color(hex: "#FAFAF8")!
        }
    }
    var surface: Color {
        switch self {
        case .dark:  return Color(hex: "#1A1A24")!
        case .oled:  return Color(hex: "#111111")!
        case .sepia: return Color(hex: "#EDE0C4")!
        case .paper: return Color(hex: "#EFEFED")!
        }
    }
    var text: Color {
        switch self {
        case .dark:  return Color(hex: "#F0EFFF")!
        case .oled:  return .white
        case .sepia: return Color(hex: "#3B2F1E")!
        case .paper: return Color(hex: "#1A1A1A")!
        }
    }
    var subtext: Color {
        switch self {
        case .dark:  return Color(hex: "#8B8BA0")!
        case .oled:  return Color(hex: "#666666")!
        case .sepia: return Color(hex: "#7A6650")!
        case .paper: return Color(hex: "#666666")!
        }
    }
    var highlight: Color {
        switch self {
        case .dark, .oled: return Color(hex: "#FF6B35")!
        case .sepia:       return Color(hex: "#C0392B")!
        case .paper:       return Color(hex: "#E74C3C")!
        }
    }
    var isDark: Bool { self == .dark || self == .oled }

    var icon: String {
        switch self {
        case .dark:  return "moon.fill"
        case .oled:  return "circle.fill"
        case .sepia: return "cup.and.saucer.fill"
        case .paper: return "sun.max.fill"
        }
    }
}

// MARK: - Reading Document

struct ReadingDocument: Identifiable, Codable {
    let id: UUID
    var title: String
    var author: String
    var type: DocumentType
    var fileURL: URL
    var words: [String]
    var sentences: [Sentence]        // NEW: sentence-level TTS units
    var fullText: String
    var currentWordIndex: Int
    var currentSentenceIndex: Int    // NEW: track sentence position
    var bookmarks: [ReadingBookmark]
    var chapters: [Chapter]          // NEW: detected chapters
    var totalWords: Int
    var lastOpenedAt: Date
    var coverColor: Color
    var readingProgress: Double
    // Per-document audio preferences
    var preferredVoiceID: String?    // NEW: per-doc voice
    var preferredPitch: Float        // NEW: per-doc pitch (0.5–2.0)
    var preferredRate: Float?        // NEW: per-doc speed override

    init(title: String, author: String = "Unknown", type: DocumentType,
         fileURL: URL, words: [String], sentences: [Sentence],
         fullText: String, chapters: [Chapter] = []) {
        self.id = UUID()
        self.title = title
        self.author = author
        self.type = type
        self.fileURL = fileURL
        self.words = words
        self.sentences = sentences
        self.fullText = fullText
        self.currentWordIndex = 0
        self.currentSentenceIndex = 0
        self.bookmarks = []
        self.chapters = chapters
        self.totalWords = words.count
        self.lastOpenedAt = Date()
        self.coverColor = [Color.red, .blue, .purple, .green, .orange, .pink].randomElement()!
        self.readingProgress = 0.0
        self.preferredVoiceID = nil
        self.preferredPitch = 1.0
        self.preferredRate = nil
    }

    var estimatedMinutesLeft: Int {
        let remaining = totalWords - currentWordIndex
        return max(0, remaining / 180)
    }

    /// Sentence index containing a given word index
    func sentenceIndex(forWord wordIdx: Int) -> Int {
        var lo = 0, hi = sentences.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let s = sentences[mid]
            if wordIdx < s.wordStartIndex { hi = mid - 1 }
            else if wordIdx > s.wordEndIndex { lo = mid + 1 }
            else { return mid }
        }
        return max(0, min(lo, sentences.count - 1))
    }

    mutating func addBookmark(at wordIndex: Int, note: String = "") {
        let sIdx = sentenceIndex(forWord: wordIndex)
        let contextStart = max(0, wordIndex - 5)
        let contextEnd = min(words.count - 1, wordIndex + 10)
        let context = words[contextStart...contextEnd].joined(separator: " ")
        bookmarks.append(ReadingBookmark(wordIndex: wordIndex, sentenceIndex: sIdx,
                                         note: note, pageContext: context))
    }

    // MARK: - Codable

    enum CodingKeys: String, CodingKey {
        case id, title, author, type, fileURL, words, sentences, fullText
        case currentWordIndex, currentSentenceIndex, bookmarks, chapters
        case totalWords, lastOpenedAt, coverColorHex, readingProgress
        case preferredVoiceID, preferredPitch, preferredRate
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        author = try c.decode(String.self, forKey: .author)
        type = try c.decode(DocumentType.self, forKey: .type)
        fileURL = try c.decode(URL.self, forKey: .fileURL)
        words = try c.decode([String].self, forKey: .words)
        sentences = (try? c.decode([Sentence].self, forKey: .sentences)) ?? []
        fullText = try c.decode(String.self, forKey: .fullText)
        currentWordIndex = try c.decode(Int.self, forKey: .currentWordIndex)
        currentSentenceIndex = (try? c.decode(Int.self, forKey: .currentSentenceIndex)) ?? 0
        bookmarks = try c.decode([ReadingBookmark].self, forKey: .bookmarks)
        chapters = (try? c.decode([Chapter].self, forKey: .chapters)) ?? []
        totalWords = try c.decode(Int.self, forKey: .totalWords)
        lastOpenedAt = try c.decode(Date.self, forKey: .lastOpenedAt)
        readingProgress = try c.decode(Double.self, forKey: .readingProgress)
        let hex = try c.decodeIfPresent(String.self, forKey: .coverColorHex) ?? "#6C63FF"
        coverColor = Color(hex: hex) ?? .purple
        preferredVoiceID = try? c.decodeIfPresent(String.self, forKey: .preferredVoiceID) ?? nil
        preferredPitch = (try? c.decodeIfPresent(Float.self, forKey: .preferredPitch)) ?? 1.0
        preferredRate = try? c.decodeIfPresent(Float.self, forKey: .preferredRate) ?? nil
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(author, forKey: .author)
        try c.encode(type, forKey: .type)
        try c.encode(fileURL, forKey: .fileURL)
        try c.encode(words, forKey: .words)
        try c.encode(sentences, forKey: .sentences)
        try c.encode(fullText, forKey: .fullText)
        try c.encode(currentWordIndex, forKey: .currentWordIndex)
        try c.encode(currentSentenceIndex, forKey: .currentSentenceIndex)
        try c.encode(bookmarks, forKey: .bookmarks)
        try c.encode(chapters, forKey: .chapters)
        try c.encode(totalWords, forKey: .totalWords)
        try c.encode(lastOpenedAt, forKey: .lastOpenedAt)
        try c.encode(readingProgress, forKey: .readingProgress)
        try c.encode(coverColor.toHex(), forKey: .coverColorHex)
        try c.encodeIfPresent(preferredVoiceID, forKey: .preferredVoiceID)
        try c.encode(preferredPitch, forKey: .preferredPitch)
        try c.encodeIfPresent(preferredRate, forKey: .preferredRate)
    }
}
