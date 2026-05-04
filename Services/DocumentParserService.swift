import Foundation
import PDFKit
import ZIPFoundation // For EPUB/DOCX (add via SPM)

// MARK: - Document Parser Service

class DocumentParserService {

    static func parse(url: URL, type: DocumentType) async throws -> (words: [String], fullText: String, title: String, author: String) {
        switch type {
        case .pdf:  return try await parsePDF(url: url)
        case .epub: return try await parseEPUB(url: url)
        case .docx: return try await parseDOCX(url: url)
        case .txt:  return try await parseTXT(url: url)
        }
    }

    // MARK: - PDF

    static func parsePDF(url: URL) async throws -> (words: [String], fullText: String, title: String, author: String) {
        return try await Task.detached(priority: .userInitiated) {
            guard let pdf = PDFDocument(url: url) else {
                throw ParserError.cannotOpen("Failed to open PDF")
            }

            var fullText = ""
            let pageCount = pdf.pageCount
            for i in 0..<pageCount {
                if let page = pdf.page(at: i), let content = page.string {
                    fullText += content + " "
                }
            }

            let title = pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
                ?? url.deletingPathExtension().lastPathComponent
            let author = pdf.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String ?? "Unknown"

            let words = tokenize(text: fullText)
            return (words, fullText, title, author)
        }.value
    }

    // MARK: - EPUB

    static func parseEPUB(url: URL) async throws -> (words: [String], fullText: String, title: String, author: String) {
        return try await Task.detached(priority: .userInitiated) {
            // EPUB is a ZIP with HTML content files
            var extractedText = ""
            var titleFound = "Unknown Title"
            var authorFound = "Unknown Author"

            guard let archive = Archive(url: url, accessMode: .read) else {
                throw ParserError.cannotOpen("Cannot open EPUB as ZIP archive")
            }

            // Find OPF content file (contains metadata + spine)
            var opfPath: String?
            for entry in archive {
                if entry.path.hasSuffix(".opf") { opfPath = entry.path; break }
            }

            // Extract HTML content files
            var htmlFiles: [(path: String, data: Data)] = []
            for entry in archive {
                let path = entry.path.lowercased()
                if path.hasSuffix(".html") || path.hasSuffix(".xhtml") || path.hasSuffix(".htm") {
                    var data = Data()
                    _ = try archive.extract(entry) { chunk in data.append(chunk) }
                    htmlFiles.append((entry.path, data))
                }
            }

            // Sort by filename for reading order (basic heuristic)
            htmlFiles.sort { $0.path < $1.path }

            // Extract text from HTML
            for file in htmlFiles {
                if let html = String(data: file.data, encoding: .utf8) {
                    extractedText += stripHTML(html) + " "
                }
            }

            // Parse OPF for metadata
            if let opfPath = opfPath {
                for entry in archive {
                    if entry.path == opfPath {
                        var opfData = Data()
                        _ = try archive.extract(entry) { chunk in opfData.append(chunk) }
                        if let opfString = String(data: opfData, encoding: .utf8) {
                            if let title = extractXMLTag("dc:title", from: opfString) { titleFound = title }
                            if let author = extractXMLTag("dc:creator", from: opfString) { authorFound = author }
                        }
                        break
                    }
                }
            }

            if titleFound == "Unknown Title" {
                titleFound = url.deletingPathExtension().lastPathComponent
            }

            let words = tokenize(text: extractedText)
            return (words, extractedText, titleFound, authorFound)
        }.value
    }

    // MARK: - DOCX

    static func parseDOCX(url: URL) async throws -> (words: [String], fullText: String, title: String, author: String) {
        return try await Task.detached(priority: .userInitiated) {
            guard let archive = Archive(url: url, accessMode: .read) else {
                throw ParserError.cannotOpen("Cannot open DOCX as ZIP archive")
            }

            var extractedText = ""
            let targetPath = "word/document.xml"

            for entry in archive {
                if entry.path == targetPath {
                    var xmlData = Data()
                    _ = try archive.extract(entry) { chunk in xmlData.append(chunk) }
                    if let xmlString = String(data: xmlData, encoding: .utf8) {
                        extractedText = stripXMLTags(xmlString)
                    }
                    break
                }
            }

            let title = url.deletingPathExtension().lastPathComponent
            let words = tokenize(text: extractedText)
            return (words, extractedText, title, "Unknown")
        }.value
    }

    // MARK: - TXT

    static func parseTXT(url: URL) async throws -> (words: [String], fullText: String, title: String, author: String) {
        let text = try String(contentsOf: url, encoding: .utf8)
        let words = tokenize(text: text)
        return (words, text, url.deletingPathExtension().lastPathComponent, "Unknown")
    }

    // MARK: - Helpers

    /// Tokenize text preserving punctuation with each word for natural TTS chunking
    static func tokenize(text: String) -> [String] {
        // Split on whitespace, filter empty
        let raw = text.components(separatedBy: .whitespacesAndNewlines)
        return raw.filter { !$0.trimmingCharacters(in: .punctuationCharacters).isEmpty && !$0.isEmpty }
    }

    static func stripHTML(_ html: String) -> String {
        var result = html
        // Remove script/style blocks
        result = result.replacingOccurrences(of: "<script[^>]*>[\\s\\S]*?</script>", with: " ", options: .regularExpression)
        result = result.replacingOccurrences(of: "<style[^>]*>[\\s\\S]*?</style>", with: " ", options: .regularExpression)
        // Add spaces for block elements
        for tag in ["p", "div", "br", "h1", "h2", "h3", "h4", "h5", "h6", "li", "tr", "td"] {
            result = result.replacingOccurrences(of: "<\(tag)[^>]*>", with: " ", options: .regularExpression)
            result = result.replacingOccurrences(of: "</\(tag)>", with: " ", options: .regularExpression)
        }
        // Remove remaining tags
        result = result.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        // Decode HTML entities
        result = result.replacingOccurrences(of: "&amp;", with: "&")
        result = result.replacingOccurrences(of: "&lt;", with: "<")
        result = result.replacingOccurrences(of: "&gt;", with: ">")
        result = result.replacingOccurrences(of: "&nbsp;", with: " ")
        result = result.replacingOccurrences(of: "&#39;", with: "'")
        result = result.replacingOccurrences(of: "&quot;", with: "\"")
        return result
    }

    static func stripXMLTags(_ xml: String) -> String {
        // Extract text content from w:t tags in DOCX XML
        var result = ""
        let pattern = "<w:t[^>]*>([^<]*)</w:t>"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let matches = regex.matches(in: xml, range: NSRange(xml.startIndex..., in: xml))
            for match in matches {
                if let range = Range(match.range(at: 1), in: xml) {
                    result += xml[range] + " "
                }
            }
        }
        return result
    }

    static func extractXMLTag(_ tag: String, from xml: String) -> String? {
        let pattern = "<\(tag)[^>]*>([^<]*)</\(tag)>"
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
           let range = Range(match.range(at: 1), in: xml) {
            let value = String(xml[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        return nil
    }

    static func detectType(from url: URL) -> DocumentType? {
        switch url.pathExtension.lowercased() {
        case "pdf":  return .pdf
        case "epub": return .epub
        case "docx": return .docx
        case "txt":  return .txt
        default:     return nil
        }
    }
}

// MARK: - Errors

enum ParserError: LocalizedError {
    case cannotOpen(String)
    case unsupportedFormat
    case emptyDocument

    var errorDescription: String? {
        switch self {
        case .cannotOpen(let msg): return msg
        case .unsupportedFormat: return "This file format is not supported."
        case .emptyDocument: return "The document appears to be empty."
        }
    }
}
