import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var library: DocumentLibrary
    @EnvironmentObject var player: AudioPlayerService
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
                Color.speakBG.ignoresSafeArea()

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
        player.load(document: doc, startAt: doc.currentWordIndex)
        player.play()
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
    @State private var pressed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Cover
            ZStack {
                LinearGradient(colors: [doc.coverColor, doc.coverColor.opacity(0.6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack {
                    Image(systemName: doc.type.icon)
                        .font(.system(size: 36))
                        .foregroundColor(.white.opacity(0.9))
                    Text(doc.type.rawValue.uppercased())
                        .font(.caption2).fontWeight(.bold)
                        .foregroundColor(.white.opacity(0.7))
                }
            }
            .frame(height: 140)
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
                    .foregroundColor(.speakText)
                    .lineLimit(2)
                Text(doc.author)
                    .font(.caption).foregroundColor(.speakSubtext)
                    .lineLimit(1)

                HStack {
                    Text("\(doc.estimatedMinutesLeft) min left")
                        .font(.caption2).foregroundColor(.speakAccent)
                    Spacer()
                    Text("\(Int(doc.readingProgress * 100))%")
                        .font(.caption2).foregroundColor(.speakSubtext)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
        .background(Color.speakCard)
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
    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "books.vertical")
                .font(.system(size: 64))
                .foregroundColor(.speakSubtext)
            Text("Your Library is Empty")
                .font(.title2.bold()).foregroundColor(.speakText)
            Text("Import a PDF, EPUB, DOCX, or TXT file to start listening.")
                .multilineTextAlignment(.center)
                .foregroundColor(.speakSubtext)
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
        .background(Color.speakBG)
    }
}
