import Foundation
import Combine
import SwiftUI

class DocumentLibrary: ObservableObject {
    @Published var documents: [ReadingDocument] = []
    @Published var currentDocument: ReadingDocument?

    private let fileManager = FileManager.default
    private let saveQueue = DispatchQueue(label: "com.speakflow.library", qos: .utility)

    // Separate storage keys
    // Metadata (small): title, author, progress, bookmarks, chapters — saved often
    // Content (large): words, sentences, fullText — saved once on import, never again
    private let metaKey = "speakflow_metadata_v2"

    init() {
        loadLibrary()
    }

    // MARK: - CRUD

    func addDocument(_ doc: ReadingDocument) {
        documents.insert(doc, at: 0)
        // Save content (words/sentences) to a file — done once, on background
        saveContent(doc)
        // Save metadata to UserDefaults
        saveMetadata()
    }

    func removeDocument(id: UUID) {
        documents.removeAll { $0.id == id }
        if currentDocument?.id == id { currentDocument = nil }
        deleteContent(id: id)
        saveMetadata()
    }

    func openDocument(_ doc: ReadingDocument) {
        // Just update in-memory state and currentDocument
        // No disk write needed just for opening
        if let idx = documents.firstIndex(where: { $0.id == doc.id }) {
            documents[idx].lastOpenedAt = Date()
            currentDocument = documents[idx]
        } else {
            currentDocument = doc
        }
        // Save lastOpenedAt in background — not urgent
        saveQueue.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.saveMetadataSync()
        }
    }

    func updateProgress(docID: UUID, wordIndex: Int, sentenceIndex: Int = 0) {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        documents[idx].currentWordIndex = wordIndex
        documents[idx].currentSentenceIndex = sentenceIndex
        documents[idx].readingProgress = Double(wordIndex) / Double(max(1, documents[idx].totalWords))
        if currentDocument?.id == docID {
            currentDocument = documents[idx]
        }
        // Save every 20 words, on background thread — never blocks UI
        if wordIndex % 20 == 0 {
            saveQueue.async { [weak self] in self?.saveMetadataSync() }
        }
    }

    func updateDocument(_ doc: ReadingDocument) {
        if let idx = documents.firstIndex(where: { $0.id == doc.id }) {
            documents[idx] = doc
        }
        if currentDocument?.id == doc.id { currentDocument = doc }
        saveQueue.async { [weak self] in self?.saveMetadataSync() }
    }

    func addBookmark(to docID: UUID, at wordIndex: Int, note: String = "") {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        documents[idx].addBookmark(at: wordIndex, note: note)
        if currentDocument?.id == docID { currentDocument = documents[idx] }
        saveQueue.async { [weak self] in self?.saveMetadataSync() }
    }

    func removeBookmark(from docID: UUID, bookmarkID: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        documents[idx].bookmarks.removeAll { $0.id == bookmarkID }
        if currentDocument?.id == docID { currentDocument = documents[idx] }
        saveQueue.async { [weak self] in self?.saveMetadataSync() }
    }

    // MARK: - Persistence (split metadata / content)

    /// Lightweight metadata — everything EXCEPT words, sentences, fullText
    private struct DocMetadata: Codable {
        var id: UUID
        var title: String
        var author: String
        var type: DocumentType
        var fileURL: URL
        var currentWordIndex: Int
        var currentSentenceIndex: Int
        var totalWords: Int
        var lastOpenedAt: Date
        var coverColorHex: String
        var readingProgress: Double
        var bookmarks: [ReadingBookmark]
        var chapterTitles: [String]
        var chapterWordIndices: [Int]
        var preferredVoiceID: String?
        var preferredPitch: Float
        var preferredRate: Float?

        init(from doc: ReadingDocument) {
            id = doc.id
            title = doc.title
            author = doc.author
            type = doc.type
            fileURL = doc.fileURL
            currentWordIndex = doc.currentWordIndex
            currentSentenceIndex = doc.currentSentenceIndex
            totalWords = doc.totalWords
            lastOpenedAt = doc.lastOpenedAt
            coverColorHex = doc.coverColor.toHex()
            readingProgress = doc.readingProgress
            bookmarks = doc.bookmarks
            chapterTitles = doc.chapters.map { $0.title }
            chapterWordIndices = doc.chapters.map { $0.wordIndex }
            preferredVoiceID = doc.preferredVoiceID
            preferredPitch = doc.preferredPitch
            preferredRate = doc.preferredRate
        }
    }

    /// Heavy content — words, sentences, fullText — stored as a file per document
    private struct DocContent: Codable {
        var words: [String]
        var sentences: [Sentence]
        var fullText: String
    }

    private func saveMetadata() {
        saveQueue.async { [weak self] in self?.saveMetadataSync() }
    }

    private func saveMetadataSync() {
        let metas = documents.map { DocMetadata(from: $0) }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(metas) {
            UserDefaults.standard.set(data, forKey: metaKey)
        }
    }

    private func saveContent(_ doc: ReadingDocument) {
        saveQueue.async { [weak self] in
            guard let self = self else { return }
            let content = DocContent(words: doc.words, sentences: doc.sentences, fullText: doc.fullText)
            let encoder = JSONEncoder()
            if let data = try? encoder.encode(content) {
                let url = self.contentURL(for: doc.id)
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private func loadContent(for id: UUID) -> DocContent? {
        let url = contentURL(for: id)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        return try? decoder.decode(DocContent.self, from: data)
    }

    private func deleteContent(id: UUID) {
        saveQueue.async { [weak self] in
            guard let self = self else { return }
            try? self.fileManager.removeItem(at: self.contentURL(for: id))
        }
    }

    private func contentURL(for id: UUID) -> URL {
        documentsDirectory().appendingPathComponent("speakflow_content_\(id.uuidString).json")
    }

    private func loadLibrary() {
        guard let data = UserDefaults.standard.data(forKey: metaKey) else {
            // Try loading old format as fallback
            loadLegacyLibrary()
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let metas = try? decoder.decode([DocMetadata].self, from: data) else { return }

        documents = metas.compactMap { meta -> ReadingDocument? in
            // Load content from file
            let content = loadContent(for: meta.id)
            let chapters = zip(meta.chapterTitles, meta.chapterWordIndices).map {
                Chapter(title: $0.0, wordIndex: $0.1, sentenceIndex: 0)
            }
            var doc = ReadingDocument(
                title: meta.title,
                author: meta.author,
                type: meta.type,
                fileURL: meta.fileURL,
                words: content?.words ?? [],
                sentences: content?.sentences ?? [],
                fullText: content?.fullText ?? "",
                chapters: chapters
            )
            // Restore saved state
            doc.currentWordIndex = meta.currentWordIndex
            doc.currentSentenceIndex = meta.currentSentenceIndex
            doc.totalWords = meta.totalWords
            doc.lastOpenedAt = meta.lastOpenedAt
            doc.coverColor = Color(hex: meta.colorHex) ?? .purple
            doc.readingProgress = meta.readingProgress
            doc.bookmarks = meta.bookmarks
            doc.preferredVoiceID = meta.preferredVoiceID
            doc.preferredPitch = meta.preferredPitch
            doc.preferredRate = meta.preferredRate
            return doc
        }
    }

    /// Migrate from old format where everything was in UserDefaults
    private func loadLegacyLibrary() {
        let oldKey = "speakflow_library"
        guard let data = UserDefaults.standard.data(forKey: oldKey) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let docs = try? decoder.decode([ReadingDocument].self, from: data) {
            documents = docs
            // Migrate: save in new split format
            docs.forEach { saveContent($0) }
            saveMetadataSync()
            UserDefaults.standard.removeObject(forKey: oldKey)
        }
    }

    // MARK: - App Documents Directory

    func documentsDirectory() -> URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    func copyFileToDocuments(from url: URL) throws -> URL {
        let dest = documentsDirectory().appendingPathComponent(url.lastPathComponent)
        if fileManager.fileExists(atPath: dest.path) {
            try fileManager.removeItem(at: dest)
        }
        try fileManager.copyItem(at: url, to: dest)
        return dest
    }
}

// MARK: - Fix missing colorHex accessor on DocMetadata
private extension DocumentLibrary.DocMetadata {
    // Alias to avoid confusion with 'coverColorHex'
    var colorHex: String { coverColorHex }
}
