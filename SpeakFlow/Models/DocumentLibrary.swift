import PDFKit
import Foundation
import Combine
import SwiftUI

class DocumentLibrary: ObservableObject {
    @Published var documents: [ReadingDocument] = []
    @Published var currentDocument: ReadingDocument?

    private let fileManager = FileManager.default
    private let saveQueue = DispatchQueue(label: "com.speakflow.save", qos: .utility)

    init() {
        loadAllDocuments()
    }

    // MARK: - Public API

    func addDocument(_ doc: ReadingDocument) {
        documents.insert(doc, at: 0)
        currentDocument = doc
        saveQueue.async { [weak self] in
            guard let self = self else { return }
            self.saveDocumentSync(doc)
            // Generate thumbnail for all doc types
            self.generateThumbnail(for: doc)
            let ids = self.documents.map { $0.id.uuidString }
            if let data = try? JSONEncoder().encode(ids) {
                try? data.write(to: self.indexURL, options: .atomic)
            }
        }
    }

    /// Renders the first page of a PDF to a small JPEG stored alongside the doc file.
    private func generateThumbnail(for doc: ReadingDocument) {
        if doc.type == .pdf {
            generatePDFThumbnail(for: doc)
        } else if doc.type == .epub {
            generateTextThumbnail(for: doc)
        }
    }

    private func generatePDFThumbnail(for doc: ReadingDocument) {
        guard let pdf = PDFKit.PDFDocument(url: doc.fileURL),
              let page = pdf.page(at: 0) else { return }
        let bounds = page.bounds(for: .mediaBox)
        let scale: CGFloat = 400 / max(bounds.width, bounds.height)
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.cgContext.scaleBy(x: scale, y: scale)
            page.draw(with: .mediaBox, to: ctx.cgContext)
        }
        if let jpeg = image.jpegData(compressionQuality: 0.75) {
            try? jpeg.write(to: thumbnailURL(for: doc.id), options: .atomic)
        }
    }

    /// For EPUB/DOCX/TXT: render the first ~300 words as styled text on a coloured background
    private func generateTextThumbnail(for doc: ReadingDocument) {
        let size = CGSize(width: 400, height: 560)
        let renderer = UIGraphicsImageRenderer(size: size)
        // Pick a warm background from the doc's cover color (stored as hex)
        let bgColor = UIColor.systemBackground
        let preview = doc.words.prefix(60).joined(separator: " ")

        let image = renderer.image { ctx in
            // Background
            bgColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            // Linen texture overlay
            UIColor(white: 0.95, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            // Text
            let paraStyle = NSMutableParagraphStyle()
            paraStyle.lineSpacing = 6
            paraStyle.alignment = .left

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "Georgia", size: 13) ?? UIFont.systemFont(ofSize: 13),
                .foregroundColor: UIColor.darkText,
                .paragraphStyle: paraStyle
            ]
            let textRect = CGRect(x: 24, y: 32, width: size.width - 48, height: size.height - 64)
            (preview as NSString).draw(in: textRect, withAttributes: attrs)

            // Fade overlay at bottom
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor.clear.cgColor, bgColor.cgColor] as CFArray,
                locations: [0.6, 1.0]
            )!
            ctx.cgContext.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: size.height * 0.5),
                end: CGPoint(x: 0, y: size.height),
                options: []
            )
        }
        if let jpeg = image.jpegData(compressionQuality: 0.75) {
            try? jpeg.write(to: thumbnailURL(for: doc.id), options: .atomic)
        }
    }

    func thumbnailURL(for id: UUID) -> URL {
        documentsDirectory().appendingPathComponent("thumb_\(id.uuidString).jpg")
    }

    func thumbnailImage(for id: UUID) -> UIImage? {
        let url = thumbnailURL(for: id)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func removeDocument(id: UUID) {
        documents.removeAll { $0.id == id }
        if currentDocument?.id == id { currentDocument = nil }
        saveQueue.async { [weak self] in
            guard let self = self else { return }
            let url = self.docURL(for: id)
            try? self.fileManager.removeItem(at: url)
            DispatchQueue.main.async { self.saveIndex() }
        }
    }

    func openDocument(_ doc: ReadingDocument) {
        // Always use the in-memory doc which has words populated
        if let idx = documents.firstIndex(where: { $0.id == doc.id }) {
            documents[idx].lastOpenedAt = Date()
            currentDocument = documents[idx]
        } else {
            currentDocument = doc
        }
    }

    func updateProgress(docID: UUID, wordIndex: Int, sentenceIndex: Int = 0) {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        documents[idx].currentWordIndex     = wordIndex
        documents[idx].currentSentenceIndex = sentenceIndex
        documents[idx].readingProgress = Double(wordIndex) / Double(max(1, documents[idx].totalWords))
        // IMPORTANT: do NOT update currentDocument here.
        // currentDocument is only updated on openDocument/addDocument.
        // Updating it here on every word causes SwiftUI to re-render ReaderView
        // with a fresh doc reference, which desyncs doc.sentences from player.sentences.
        if wordIndex % 30 == 0 {
            let doc = documents[idx]
            saveQueue.async { [weak self] in self?.saveDocumentSync(doc) }
        }
    }

    func updateDocument(_ doc: ReadingDocument) {
        if let idx = documents.firstIndex(where: { $0.id == doc.id }) {
            documents[idx] = doc
        }
        if currentDocument?.id == doc.id { currentDocument = doc }
        saveQueue.async { [weak self] in self?.saveDocumentSync(doc) }
    }

    func addBookmark(to docID: UUID, at wordIndex: Int, note: String = "") {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        documents[idx].addBookmark(at: wordIndex, note: note)
        if currentDocument?.id == docID { currentDocument = documents[idx] }
        let doc = documents[idx]
        saveQueue.async { [weak self] in self?.saveDocumentSync(doc) }
    }

    func removeBookmark(from docID: UUID, bookmarkID: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        documents[idx].bookmarks.removeAll { $0.id == bookmarkID }
        if currentDocument?.id == docID { currentDocument = documents[idx] }
        let doc = documents[idx]
        saveQueue.async { [weak self] in self?.saveDocumentSync(doc) }
    }

    // MARK: - Storage
    // Each document is saved as its own JSON file: <docID>.speakflow
    // An index file lists the IDs in order.
    // This avoids encoding the entire library at once.

    private func docURL(for id: UUID) -> URL {
        documentsDirectory().appendingPathComponent("\(id.uuidString).speakflow")
    }

    private var indexURL: URL {
        documentsDirectory().appendingPathComponent("speakflow_index.json")
    }

    private func saveDocument(_ doc: ReadingDocument) {
        saveQueue.async { [weak self] in self?.saveDocumentSync(doc) }
    }

    private func saveDocumentSync(_ doc: ReadingDocument) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(doc) else { return }
        try? data.write(to: docURL(for: doc.id), options: .atomic)
    }

    func saveIndex() {
        let ids = documents.map { $0.id.uuidString }
        let url = indexURL
        saveQueue.async {
            if let data = try? JSONEncoder().encode(ids) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private func loadAllDocuments() {
        // Load index to get order
        var orderedIDs: [String] = []
        if let data = try? Data(contentsOf: indexURL),
           let ids  = try? JSONDecoder().decode([String].self, from: data) {
            orderedIDs = ids
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if orderedIDs.isEmpty {
            // No index — scan directory for any .speakflow files
            let dir = documentsDirectory()
            if let files = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                orderedIDs = files
                    .filter { $0.pathExtension == "speakflow" }
                    .map { $0.deletingPathExtension().lastPathComponent }
            }
        }

        // Load each document file
        var loaded: [ReadingDocument] = []
        for idStr in orderedIDs {
            guard let id = UUID(uuidString: idStr) else { continue }
            let url = docURL(for: id)
            guard let data = try? Data(contentsOf: url),
                  let doc  = try? decoder.decode(ReadingDocument.self, from: data) else { continue }
            loaded.append(doc)
        }

        // Fallback: try old UserDefaults formats
        if loaded.isEmpty { loaded = loadLegacy() }

        documents = loaded
    }

    private func loadLegacy() -> [ReadingDocument] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        // Try new metadata format
        for key in ["speakflow_metadata_v2", "speakflow_library"] {
            guard let data = UserDefaults.standard.data(forKey: key) else { continue }
            if let docs = try? decoder.decode([ReadingDocument].self, from: data) {
                // Migrate to new file-based storage
                docs.forEach { saveDocumentSync($0) }
                let ids = docs.map { $0.id.uuidString }
                if let idData = try? JSONEncoder().encode(ids) {
                    try? idData.write(to: indexURL, options: .atomic)
                }
                UserDefaults.standard.removeObject(forKey: key)
                return docs
            }
        }
        return []
    }

    // MARK: - Helpers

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
