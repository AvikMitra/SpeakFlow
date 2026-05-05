import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var themeManager: ThemeManager
    @State private var showImporter = false
    @State private var importError: String?
    @State private var isImporting = false
    @State private var searchText = ""

    var filteredDocs: [ReadingDocument] {
        if searchText.isEmpty { return library.documents }
        return library.documents.filter {
            $0.title.localizedCaseInsensitiveContains(searchText) ||
            $0.author.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationView {
            ZStack {
                themeManager.current.background.ignoresSafeArea()

                if library.documents.isEmpty {
                    EmptyLibraryView { showImporter = true }
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                            ForEach(filteredDocs) { doc in
                                DocumentCard(doc: doc)
                                    .onTapGesture { openDocument(doc) }
                                    .contextMenu {
                                        Button("Open") { openDocument(doc) }
                                        Button("Delete", role: .destructive) { library.removeDocument(id: doc.id) }
                                    }
                            }
                        }
                        .padding()
                        .padding(.bottom, 100)
                    }
                }

                // Loading overlay
                if isImporting {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.5).tint(.speakAccent)
                        Text("Importing document…").foregroundColor(.speakText).font(.subheadline)
                    }
                    .padding(32)
                    .background(Color.speakCard.cornerRadius(20))
                }
            }
            .navigationTitle("My Library")
            .foregroundColor(themeManager.current.text)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showImporter = true } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundColor(.speakAccent)
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search books…")
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.pdf, UTType(filenameExtension: "epub")!, UTType(filenameExtension: "docx")!, .plainText],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result)
            }
            .alert("Import Error", isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )) {
                Button("OK") { importError = nil }
            } message: {
                Text(importError ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    private func openDocument(_ doc: ReadingDocument) {
        library.openDocument(doc)
        DispatchQueue.main.async {
            player.load(document: doc, startAt: doc.currentWordIndex)
            player.play()
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.startAccessingSecurityScopedResource() else {
                importError = "Cannot access file. Please try again."
                return
            }
            isImporting = true

            Task {
                defer {
                    url.stopAccessingSecurityScopedResource()
                    DispatchQueue.main.async { isImporting = false }
                }
                do {
                    let destURL = try library.copyFileToDocuments(from: url)
                    guard let type = DocumentParserService.detectType(from: destURL) else {
                        throw ParserError.unsupportedFormat
                    }
                    let parsed = try await DocumentParserService.parse(url: destURL, type: type)
                    guard !parsed.words.isEmpty else { throw ParserError.emptyDocument }
                    let doc = ReadingDocument(
                        title: parsed.title,
                        author: parsed.author,
                        type: type,
                        fileURL: destURL,
                        words: parsed.words,
                        sentences: parsed.sentences,
                        fullText: parsed.fullText,
                        chapters: parsed.chapters
                    )
                    await MainActor.run { library.addDocument(doc) }
                } catch {
                    await MainActor.run { importError = error.localizedDescription }
                }
            }

        case .failure(let error):
            importError = error.localizedDescription
        }
    }
}

// MARK: - Document Card

struct DocumentCard: View {
    let doc: ReadingDocument
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var library: DocumentLibrary
    @State private var pressed = false

    // Extract a short preview from the document text
    var previewText: String {
        let words = doc.words
        guard words.count > 10 else { return doc.title }
        // Skip past any title/header words at the start
        let start = min(15, words.count - 1)
        let end   = min(start + 30, words.count)
        return words[start..<end].joined(separator: " ") + "…"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Cover — PDF thumbnail or gradient fallback
            ZStack(alignment: .bottomLeading) {
                // Background: PDF thumbnail if available, else gradient
                if let thumb = library.thumbnailImage(for: doc.id) {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 160)
                        .clipped()
                        .overlay(Color.black.opacity(0.25))
                } else {
                    LinearGradient(
                        colors: [doc.coverColor.opacity(0.95), doc.coverColor.opacity(0.6)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    // Faint text preview as texture for non-PDF
                    Text(previewText)
                        .font(.system(size: 8, design: .serif))
                        .foregroundColor(.white.opacity(0.15))
                        .lineLimit(8)
                        .multilineTextAlignment(.leading)
                        .padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }

                // Format badge top-right
                VStack {
                    HStack {
                        Spacer()
                        Text(doc.type.rawValue.uppercased())
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white.opacity(0.95))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Color.black.opacity(0.35).cornerRadius(4))
                            .padding(8)
                    }
                    Spacer()
                }

                // Title + author overlay at bottom
                VStack(alignment: .leading, spacing: 2) {
                    Text(doc.title)
                        .font(.system(size: 12, weight: .bold, design: .serif))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                    if doc.author != "Unknown" {
                        Text(doc.author)
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.85))
                            .lineLimit(1)
                            .shadow(color: .black.opacity(0.5), radius: 2)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.6)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
            }
            .frame(height: 160)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Color.speakSurface
                    Color.speakAccent.frame(width: geo.size.width * doc.readingProgress)
                }
            }
            .frame(height: 3)

            // Info
            VStack(alignment: .leading, spacing: 2) {
                Text(doc.title)
                    .font(.system(.subheadline, design: .rounded)).fontWeight(.semibold)
                    .foregroundColor(themeManager.current.text)
                    .lineLimit(2)
                Text(doc.author)
                    .font(.caption).foregroundColor(themeManager.current.subtext)
                    .lineLimit(1)

                HStack {
                    Text("\(doc.estimatedMinutesLeft) min left")
                        .font(.caption2).foregroundColor(.speakAccent)
                    Spacer()
                    Text("\(Int(doc.readingProgress * 100))%")
                        .font(.caption2).foregroundColor(themeManager.current.subtext)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
        .background(themeManager.current.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
        .scaleEffect(pressed ? 0.97 : 1)
        .animation(.spring(response: 0.25), value: pressed)
        .onLongPressGesture(minimumDuration: 0.01, pressing: { pressed = $0 }, perform: {})
    }
}

// MARK: - Empty State

struct EmptyLibraryView: View {
    let action: () -> Void
    @EnvironmentObject var themeManager: ThemeManager
    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "books.vertical")
                .font(.system(size: 64))
                .foregroundColor(themeManager.current.subtext)
            Text("Your Library is Empty")
                .font(.title2.bold()).foregroundColor(themeManager.current.text)
            Text("Import a PDF, EPUB, DOCX, or TXT file to start listening.")
                .multilineTextAlignment(.center)
                .foregroundColor(themeManager.current.subtext)
                .padding(.horizontal, 32)
            Button(action: action) {
                Label("Import Document", systemImage: "plus")
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 28).padding(.vertical, 14)
                    .background(Color.speakAccent)
                    .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(themeManager.current.background)
    }
}
