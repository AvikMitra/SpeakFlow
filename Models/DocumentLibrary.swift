import Foundation
import Combine
import SwiftUI

class DocumentLibrary: ObservableObject {
    @Published var documents: [ReadingDocument] = []
    @Published var currentDocument: ReadingDocument?

    private let saveKey = "speakflow_library"
    private let fileManager = FileManager.default

    init() {
        loadLibrary()
    }

    // MARK: - CRUD

    func addDocument(_ doc: ReadingDocument) {
        documents.insert(doc, at: 0)
        saveLibrary()
    }

    func removeDocument(id: UUID) {
        documents.removeAll { $0.id == id }
        if currentDocument?.id == id { currentDocument = nil }
        saveLibrary()
    }

    func updateDocument(_ doc: ReadingDocument) {
        if let idx = documents.firstIndex(where: { $0.id == doc.id }) {
            documents[idx] = doc
        }
        if currentDocument?.id == doc.id {
            currentDocument = doc
        }
        saveLibrary()
    }

    func openDocument(_ doc: ReadingDocument) {
        var updated = doc
        updated.lastOpenedAt = Date()
        updateDocument(updated)
        currentDocument = updated
    }

    func updateProgress(docID: UUID, wordIndex: Int) {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        documents[idx].currentWordIndex = wordIndex
        documents[idx].readingProgress = Double(wordIndex) / Double(max(1, documents[idx].totalWords))
        if currentDocument?.id == docID {
            currentDocument = documents[idx]
        }
        // Debounced save — save every 10 words to avoid I/O thrash
        if wordIndex % 10 == 0 { saveLibrary() }
    }

    func addBookmark(to docID: UUID, at wordIndex: Int, note: String = "") {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        documents[idx].addBookmark(at: wordIndex, note: note)
        if currentDocument?.id == docID {
            currentDocument = documents[idx]
        }
        saveLibrary()
    }

    func removeBookmark(from docID: UUID, bookmarkID: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        documents[idx].bookmarks.removeAll { $0.id == bookmarkID }
        if currentDocument?.id == docID {
            currentDocument = documents[idx]
        }
        saveLibrary()
    }

    // MARK: - Persistence

    private func saveLibrary() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(documents) {
            UserDefaults.standard.set(data, forKey: saveKey)
        }
    }

    private func loadLibrary() {
        guard let data = UserDefaults.standard.data(forKey: saveKey) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let docs = try? decoder.decode([ReadingDocument].self, from: data) {
            documents = docs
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
