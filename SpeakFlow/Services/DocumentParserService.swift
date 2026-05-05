import Foundation
import PDFKit
import NaturalLanguage
import ZIPFoundation

// MARK: - Document Parser Service

class DocumentParserService {

    // MARK: - Public entry point

    nonisolated static func parse(url: URL, type: DocumentType) async throws
        -> (words: [String], sentences: [Sentence], fullText: String,
            title: String, author: String, chapters: [Chapter]) {

        return try await Task.detached(priority: .userInitiated) {
            let (rawText, title, author) = try extractText(url: url, type: type)
            let cleaned   = cleanText(rawText)
            let words     = tokenize(cleaned)
            guard !words.isEmpty else { throw ParserError.emptyDocument }
            let sentences = buildSentences(text: cleaned, words: words)
            var chapters  = detectChapters(text: cleaned, words: words)
            // Populate exact sentence index for each chapter now that sentences exist
            for i in 0..<chapters.count {
                let targetWord = chapters[i].wordIndex
                // First sentence whose wordStartIndex >= chapter word index
                if let sentIdx = sentences.firstIndex(where: { $0.wordStartIndex >= targetWord }) {
                    chapters[i].sentenceIndex = sentIdx
                } else {
                    // fallback: last sentence
                    chapters[i].sentenceIndex = max(0, sentences.count - 1)
                }
            }
            return (words, sentences, cleaned, title, author, chapters)
        }.value
    }

    // MARK: - Text extraction

    nonisolated private static func extractText(url: URL, type: DocumentType) throws
        -> (text: String, title: String, author: String) {
        switch type {
        case .pdf:  return try extractPDF(url: url)
        case .epub: return try extractEPUB(url: url)
        case .docx: return try extractDOCX(url: url)
        case .txt:
            let text = try String(contentsOf: url, encoding: .utf8)
            return (text, url.deletingPathExtension().lastPathComponent, "Unknown")
        }
    }

    // MARK: - PDF

    nonisolated private static func extractPDF(url: URL) throws -> (String, String, String) {
        guard let pdf = PDFDocument(url: url) else {
            throw ParserError.cannotOpen("Cannot open PDF")
        }
        var pages: [String] = []
        for i in 0..<pdf.pageCount {
            guard let page = pdf.page(at: i) else { continue }
            let text = extractPageColumnAware(page: page)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pages.append(text)
            }
        }
        let full   = pages.joined(separator: "\n\n")
        let title  = pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute]  as? String
                     ?? url.deletingPathExtension().lastPathComponent
        let author = pdf.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String
                     ?? "Unknown"
        return (full, title, author)
    }

    nonisolated private static func extractPageColumnAware(page: PDFPage) -> String {
        let bounds = page.bounds(for: .mediaBox)
        guard let raw = page.string, !raw.isEmpty else { return "" }

        var positioned: [(word: String, x: CGFloat, y: CGFloat)] = []
        var searchFrom = raw.startIndex
        for word in raw.components(separatedBy: .whitespacesAndNewlines).filter({ !$0.isEmpty }) {
            guard let r = raw.range(of: word, range: searchFrom..<raw.endIndex) else { continue }
            if let sel = page.selection(for: NSRange(r, in: raw)),
               let b   = sel.bounds(for: page) as CGRect? {
                positioned.append((word, b.midX, bounds.height - b.midY))
            }
            searchFrom = r.upperBound
        }
        guard !positioned.isEmpty else { return raw }

        let xs       = positioned.map { $0.x }.sorted()
        let boundary = columnBoundary(xs: xs, pageWidth: bounds.width)
        let lineH: CGFloat = 14
        var lines: [[(String, CGFloat, CGFloat)]] = []
        var line:  [(String, CGFloat, CGFloat)]   = []
        var lineY: CGFloat = -1

        for pw in positioned.sorted(by: { $0.y < $1.y }) {
            if lineY < 0 || abs(pw.y - lineY) <= lineH {
                line.append(pw); lineY = pw.y
            } else {
                if !line.isEmpty { lines.append(line.sorted { $0.1 < $1.1 }) }
                line = [pw]; lineY = pw.y
            }
        }
        if !line.isEmpty { lines.append(line.sorted { $0.1 < $1.1 }) }

        if let b = boundary {
            let left  = lines.compactMap { l -> String? in
                let ws = l.filter { $0.1 < b }.map { $0.0 }
                return ws.isEmpty ? nil : ws.joined(separator: " ")
            }
            let right = lines.compactMap { l -> String? in
                let ws = l.filter { $0.1 >= b }.map { $0.0 }
                return ws.isEmpty ? nil : ws.joined(separator: " ")
            }
            return (left + right).joined(separator: "\n")
        }
        return lines.map { $0.map { $0.0 }.joined(separator: " ") }.joined(separator: "\n")
    }

    nonisolated private static func columnBoundary(xs: [CGFloat], pageWidth: CGFloat) -> CGFloat? {
        guard xs.count > 20 else { return nil }
        let buckets = 20
        let bw = pageWidth / CGFloat(buckets)
        var counts = [Int](repeating: 0, count: buckets)
        xs.forEach { counts[min(Int($0 / bw), buckets - 1)] += 1 }
        let avg = xs.count / buckets
        let mid1 = buckets / 3, mid2 = 2 * buckets / 3
        var minB = mid1, minC = counts[mid1]
        for i in mid1...mid2 { if counts[i] < minC { minC = counts[i]; minB = i } }
        return minC < avg / 3 ? CGFloat(minB) * bw + bw / 2 : nil
    }

    // MARK: - EPUB

    nonisolated private static func extractEPUB(url: URL) throws -> (String, String, String) {
        guard let archive = Archive(url: url, accessMode: .read) else {
            throw ParserError.cannotOpen("Cannot open EPUB")
        }
        var title  = url.deletingPathExtension().lastPathComponent
        var author = "Unknown"
        var spineOrder: [String] = []
        var htmlMap: [String: Data] = [:]

        for entry in archive where entry.path.hasSuffix(".opf") {
            var d = Data()
            _ = try archive.extract(entry) { d.append($0) }
            if let s = String(data: d, encoding: .utf8) {
                if let t = xmlTag("dc:title",   in: s) { title  = t }
                if let a = xmlTag("dc:creator", in: s) { author = a }
                let base = (entry.path as NSString).deletingLastPathComponent
                spineOrder = spineItems(opf: s, base: base)
            }
            break
        }

        for entry in archive {
            let p = entry.path.lowercased()
            guard p.hasSuffix(".html") || p.hasSuffix(".xhtml") || p.hasSuffix(".htm") else { continue }
            var d = Data()
            _ = try archive.extract(entry) { d.append($0) }
            htmlMap[entry.path] = d
            htmlMap[(entry.path as NSString).lastPathComponent] = d
        }

        let ordered = spineOrder.isEmpty ? htmlMap.keys.sorted() : spineOrder
        var text = ""
        for path in ordered {
            if let d = htmlMap[path] ?? htmlMap[(path as NSString).lastPathComponent],
               let s = String(data: d, encoding: .utf8) {
                text += stripHTML(s) + "\n"
            }
        }
        return (text, title, author)
    }

    // MARK: - DOCX

    nonisolated private static func extractDOCX(url: URL) throws -> (String, String, String) {
        guard let archive = Archive(url: url, accessMode: .read) else {
            throw ParserError.cannotOpen("Cannot open DOCX")
        }
        var text = ""
        for entry in archive where entry.path == "word/document.xml" {
            var d = Data()
            _ = try archive.extract(entry) { d.append($0) }
            if let s = String(data: d, encoding: .utf8) { text = docxText(s) }
            break
        }
        return (text, url.deletingPathExtension().lastPathComponent, "Unknown")
    }

    // MARK: - Text cleaning

    nonisolated private static func cleanText(_ text: String) -> String {
        var t = text
        t = t.replacingOccurrences(of: "-\\s*\n\\s*", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?m)^\\s*\\d{1,4}\\s*$", with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Tokeniser

    nonisolated static func tokenize(_ text: String) -> [String] {
        var result: [String] = []
        result.reserveCapacity(text.count / 5)
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords]) { sub, _, _, _ in
            if let w = sub, !w.isEmpty { result.append(w) }
        }
        return result
    }

    // MARK: - Sentence builder

    nonisolated static func buildSentences(text: String, words: [String]) -> [Sentence] {
        var sentences: [Sentence] = []
        sentences.reserveCapacity(words.count / 12)

        let tok = NLTokenizer(unit: .sentence)
        tok.string = text
        var wordCursor = 0

        tok.enumerateTokens(in: text.startIndex..<text.endIndex) { sentRange, _ in
            let sentText = String(text[sentRange])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard sentText.count > 2, sentText.contains(where: { $0.isLetter }) else { return true }

            var sentWordCount = 0
            sentText.enumerateSubstrings(in: sentText.startIndex..., options: [.byWords]) { w, _, _, _ in
                if w != nil { sentWordCount += 1 }
            }
            guard sentWordCount > 0 else { return true }

            let startIdx = wordCursor
            let endIdx   = min(wordCursor + sentWordCount - 1, words.count - 1)
            guard startIdx < words.count else { return false }

            if sentWordCount > 60 {
                let chunks = splitSentence(sentText, startIdx: startIdx, words: words)
                sentences.append(contentsOf: chunks)
            } else {
                sentences.append(Sentence(text: sentText,
                                          wordStartIndex: startIdx,
                                          wordEndIndex: endIdx))
            }
            wordCursor += sentWordCount
            return wordCursor < words.count
        }

        if sentences.isEmpty {
            var i = 0
            while i < words.count {
                let end  = min(i + 20, words.count - 1)
                let t    = words[i...end].joined(separator: " ")
                sentences.append(Sentence(text: t, wordStartIndex: i, wordEndIndex: end))
                i += 21
            }
        }
        return sentences
    }

    nonisolated private static func splitSentence(_ text: String, startIdx: Int,
                                                   words: [String]) -> [Sentence] {
        var chunks: [Sentence] = []
        var chunkWords: [String] = []
        var chunkStart = startIdx
        var globalIdx  = startIdx

        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords]) { w, _, _, _ in
            guard let word = w, globalIdx < words.count else { return }
            chunkWords.append(word)
            globalIdx += 1
            let last = chunkWords.last?.last
            if chunkWords.count >= 20 && (last == "," || last == ";" || last == ":") {
                let end = globalIdx - 1
                chunks.append(Sentence(text: chunkWords.joined(separator: " "),
                                       wordStartIndex: chunkStart, wordEndIndex: end))
                chunkStart = globalIdx
                chunkWords = []
            }
        }
        if !chunkWords.isEmpty {
            chunks.append(Sentence(text: chunkWords.joined(separator: " "),
                                   wordStartIndex: chunkStart,
                                   wordEndIndex: min(globalIdx - 1, words.count - 1)))
        }
        return chunks.isEmpty
            ? [Sentence(text: text, wordStartIndex: startIdx,
                        wordEndIndex: min(startIdx + 59, words.count - 1))]
            : chunks
    }

    // MARK: - Chapter detection
    // Finds heading text in the actual word array — zero drift from tokenizer.

    nonisolated static func detectChapters(text: String, words: [String]) -> [Chapter] {
        let lines = text.components(separatedBy: "\n")

        let chapterRx = try? NSRegularExpression(
            pattern: #"^(chapter|part|section|prologue|epilogue|introduction|preface|afterword|conclusion)\s*[\d\w\-:]*\s*$"#,
            options: [.caseInsensitive]
        )
        let numberedRx = try? NSRegularExpression(
            pattern: #"^(chapter|part)\s+(\d+|[ivxlcdmIVXLCDM]+)[\s\-–:]*\w*$"#,
            options: [.caseInsensitive]
        )

        var headingTexts: [String] = []
        var prevLineBlank = true
        var seenOnce  = Set<String>()
        var seenTwice = Set<String>()

        for (lineIdx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { prevLineBlank = true; continue }

            let nsLine   = trimmed as NSString
            let range    = NSRange(location: 0, length: nsLine.length)
            let wordCount = trimmed.split(separator: " ").count
            guard wordCount <= 10 else { prevLineBlank = false; continue }

            let matchesChapter  = chapterRx?.firstMatch(in: trimmed, range: range) != nil
            let matchesNumbered = numberedRx?.firstMatch(in: trimmed, range: range) != nil
            let letters  = trimmed.filter { $0.isLetter }
            let nextBlank = lineIdx + 1 < lines.count &&
                lines[lineIdx + 1].trimmingCharacters(in: .whitespaces).isEmpty
            let isAllCaps = wordCount >= 2 && wordCount <= 6 &&
                !letters.isEmpty && letters == letters.uppercased()
            let isHeading = matchesChapter || matchesNumbered ||
                (isAllCaps && prevLineBlank && nextBlank)

            if isHeading {
                let key = trimmed.lowercased()
                if seenOnce.contains(key) { seenTwice.insert(key) }
                else { seenOnce.insert(key) }
                headingTexts.append(trimmed)
            }
            prevLineBlank = false
        }

        guard !headingTexts.isEmpty else {
            return [Chapter(title: "Beginning", wordIndex: 0, sentenceIndex: 0)]
        }

        var chapters: [Chapter] = []
        let tocThreshold = max(50, words.count / 20)

        for heading in headingTexts {
            let key          = heading.lowercased()
            let headingWords = tokenize(heading)
            guard !headingWords.isEmpty else { continue }

            let target          = headingWords.map { $0.lowercased() }
            var searchFrom      = 0
            var foundIdx: Int?  = nil
            var occurrenceCount = 0
            let needed          = seenTwice.contains(key) ? 2 : 1

            outer: for i in searchFrom..<max(0, words.count - target.count + 1) {
                var match = true
                for j in 0..<target.count {
                    if words[i + j].lowercased() != target[j] { match = false; break }
                }
                if match {
                    occurrenceCount += 1
                    if occurrenceCount == needed { foundIdx = i; break outer }
                    searchFrom = i + 1
                }
            }

            if let idx = foundIdx {
                let inTOC = idx < tocThreshold && seenTwice.contains(key)
                if !inTOC && !chapters.contains(where: { $0.wordIndex == idx }) {
                    chapters.append(Chapter(title: heading, wordIndex: idx, sentenceIndex: 0))
                }
            }
        }

        chapters.sort { $0.wordIndex < $1.wordIndex }
        return chapters.isEmpty ? [Chapter(title: "Beginning", wordIndex: 0, sentenceIndex: 0)] : chapters
    }

    // MARK: - HTML / XML helpers

    nonisolated static func stripHTML(_ html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "<script[^>]*>[\\s\\S]*?</script>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "<style[^>]*>[\\s\\S]*?</style>",  with: " ", options: .regularExpression)
        for tag in ["p","div","br","h1","h2","h3","h4","h5","h6","li","td","section","article","header","footer"] {
            s = s.replacingOccurrences(of: "<\(tag)[^>]*>",  with: "\n", options: .regularExpression)
            s = s.replacingOccurrences(of: "</\(tag)>", with: "\n", options: .regularExpression)
        }
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (e, r) in [("&amp;","&"),("&lt;","<"),("&gt;",">"),("&nbsp;"," "),
                       ("&#39;","'"),("&quot;","\""),("&mdash;","—"),("&ndash;","–"),("&hellip;","…")] {
            s = s.replacingOccurrences(of: e, with: r)
        }
        s = s.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        return s
    }

    nonisolated private static func docxText(_ xml: String) -> String {
        var result = ""
        let para = xml.replacingOccurrences(of: "<w:p[ >]", with: "\n<w:p ", options: .regularExpression)
        if let rx = try? NSRegularExpression(pattern: "<w:t[^>]*>([^<]*)</w:t>") {
            for m in rx.matches(in: para, range: NSRange(para.startIndex..., in: para)) {
                if let r = Range(m.range(at: 1), in: para) { result += para[r] + " " }
            }
        }
        return result
    }

    nonisolated private static func xmlTag(_ tag: String, in xml: String) -> String? {
        let p = "<\(tag)[^>]*>([^<]+)</\(tag)>"
        guard let rx = try? NSRegularExpression(pattern: p),
              let m  = rx.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
              let r  = Range(m.range(at: 1), in: xml) else { return nil }
        let v = String(xml[r]).trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : v
    }

    nonisolated private static func spineItems(opf: String, base: String) -> [String] {
        var idHref: [String: String] = [:]
        if let rx = try? NSRegularExpression(pattern: #"<item[^>]+id="([^"]+)"[^>]+href="([^"]+)""#) {
            for m in rx.matches(in: opf, range: NSRange(opf.startIndex..., in: opf)) {
                if let ir = Range(m.range(at: 1), in: opf),
                   let hr = Range(m.range(at: 2), in: opf) {
                    let href = String(opf[hr])
                    idHref[String(opf[ir])] = base.isEmpty ? href : "\(base)/\(href)"
                }
            }
        }
        var order: [String] = []
        if let rx = try? NSRegularExpression(pattern: #"<itemref[^>]+idref="([^"]+)""#) {
            for m in rx.matches(in: opf, range: NSRange(opf.startIndex..., in: opf)) {
                if let r = Range(m.range(at: 1), in: opf), let h = idHref[String(opf[r])] {
                    order.append(h)
                }
            }
        }
        return order
    }

    nonisolated static func detectType(from url: URL) -> DocumentType? {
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
    case cannotOpen(String), unsupportedFormat, emptyDocument
    var errorDescription: String? {
        switch self {
        case .cannotOpen(let m): return m
        case .unsupportedFormat: return "Unsupported file format."
        case .emptyDocument:     return "Document appears to be empty."
        }
    }
}
