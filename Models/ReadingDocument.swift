import Foundation
import SwiftUI

enum DocumentType: String, Codable, CaseIterable {
    case pdf = "pdf"
    case epub = "epub"
    case docx = "docx"
    case txt = "txt"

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

struct ReadingBookmark: Identifiable, Codable {
    let id: UUID
    var wordIndex: Int
    var note: String
    var createdAt: Date
    var pageContext: String // snippet of text around bookmark

    init(wordIndex: Int, note: String = "", pageContext: String = "") {
        self.id = UUID()
        self.wordIndex = wordIndex
        self.note = note
        self.createdAt = Date()
        self.pageContext = pageContext
    }
}

struct ReadingDocument: Identifiable, Codable {
    let id: UUID
    var title: String
    var author: String
    var type: DocumentType
    var fileURL: URL
    var words: [String]          // Parsed word array for TTS
    var fullText: String         // Full extracted text
    var currentWordIndex: Int    // Reading position
    var bookmarks: [ReadingBookmark]
    var totalWords: Int
    var lastOpenedAt: Date
    var coverColor: Color        // Generated cover color
    var readingProgress: Double  // 0.0 to 1.0

    init(title: String, author: String = "Unknown", type: DocumentType, fileURL: URL, words: [String], fullText: String) {
        self.id = UUID()
        self.title = title
        self.author = author
        self.type = type
        self.fileURL = fileURL
        self.words = words
        self.fullText = fullText
        self.currentWordIndex = 0
        self.bookmarks = []
        self.totalWords = words.count
        self.lastOpenedAt = Date()
        self.coverColor = [Color.red, .blue, .purple, .green, .orange, .pink].randomElement()!
        self.readingProgress = 0.0
    }

    var estimatedMinutesLeft: Int {
        let wordsPerMinute = 180
        let remaining = totalWords - currentWordIndex
        return max(0, remaining / wordsPerMinute)
    }

    mutating func addBookmark(at index: Int, note: String = "") {
        let contextStart = max(0, index - 5)
        let contextEnd = min(words.count - 1, index + 10)
        let contextWords = words[contextStart...contextEnd].joined(separator: " ")
        let bm = ReadingBookmark(wordIndex: index, note: note, pageContext: contextWords)
        bookmarks.append(bm)
    }

    // Codable conformance for Color (stored as hex string)
    enum CodingKeys: String, CodingKey {
        case id, title, author, type, fileURL, words, fullText, currentWordIndex, bookmarks, totalWords, lastOpenedAt, coverColorHex, readingProgress
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        author = try c.decode(String.self, forKey: .author)
        type = try c.decode(DocumentType.self, forKey: .type)
        fileURL = try c.decode(URL.self, forKey: .fileURL)
        words = try c.decode([String].self, forKey: .words)
        fullText = try c.decode(String.self, forKey: .fullText)
        currentWordIndex = try c.decode(Int.self, forKey: .currentWordIndex)
        bookmarks = try c.decode([ReadingBookmark].self, forKey: .bookmarks)
        totalWords = try c.decode(Int.self, forKey: .totalWords)
        lastOpenedAt = try c.decode(Date.self, forKey: .lastOpenedAt)
        readingProgress = try c.decode(Double.self, forKey: .readingProgress)
        let hex = try c.decodeIfPresent(String.self, forKey: .coverColorHex) ?? "#6C63FF"
        coverColor = Color(hex: hex) ?? .purple
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(author, forKey: .author)
        try c.encode(type, forKey: .type)
        try c.encode(fileURL, forKey: .fileURL)
        try c.encode(words, forKey: .words)
        try c.encode(fullText, forKey: .fullText)
        try c.encode(currentWordIndex, forKey: .currentWordIndex)
        try c.encode(bookmarks, forKey: .bookmarks)
        try c.encode(totalWords, forKey: .totalWords)
        try c.encode(lastOpenedAt, forKey: .lastOpenedAt)
        try c.encode(readingProgress, forKey: .readingProgress)
        try c.encode(coverColor.toHex(), forKey: .coverColorHex)
    }
}
