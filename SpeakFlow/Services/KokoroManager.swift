// KokoroManager.swift
// Manages Kokoro model download, storage, and voice enumeration.
// KokoroEngine (synthesis) is separate — this just handles the assets.

import Foundation
import Combine

// MARK: - Kokoro Voice

struct KokoroVoice: Identifiable, Hashable, Codable {
    let id: String          // e.g. "af_heart"
    let name: String        // e.g. "Heart (American Female)"
    let accent: String      // "American" / "British"
    let gender: String      // "Female" / "Male"
    let character: String   // Short description

    // All available Kokoro voices
    static let all: [KokoroVoice] = [
        // American Female
        KokoroVoice(id: "af",          name: "Default",  accent: "American", gender: "Female", character: "Warm, expressive narrator"),
        KokoroVoice(id: "af_bella",    name: "Bella",    accent: "American", gender: "Female", character: "Clear, engaging"),
        KokoroVoice(id: "af_nicole",   name: "Nicole",   accent: "American", gender: "Female", character: "Friendly, conversational"),
        KokoroVoice(id: "af_sarah",    name: "Sarah",    accent: "American", gender: "Female", character: "Natural, warm"),
        KokoroVoice(id: "af_sky",      name: "Sky",      accent: "American", gender: "Female", character: "Light, airy tone"),
        // American Male
        KokoroVoice(id: "am_adam",     name: "Adam",     accent: "American", gender: "Male",   character: "Neutral, precise"),
        KokoroVoice(id: "am_michael",  name: "Michael",  accent: "American", gender: "Male",   character: "Deep, authoritative"),
        // British Female
        KokoroVoice(id: "bf_emma",     name: "Emma",     accent: "British",  gender: "Female", character: "Classic audiobook quality"),
        KokoroVoice(id: "bf_isabella", name: "Isabella", accent: "British",  gender: "Female", character: "Refined, literary"),
        // British Male
        KokoroVoice(id: "bm_george",   name: "George",   accent: "British",  gender: "Male",   character: "Authoritative, rich tone"),
        KokoroVoice(id: "bm_lewis",    name: "Lewis",    accent: "British",  gender: "Male",   character: "Warm British narrator"),
    ]
}

// MARK: - Download State

enum KokoroDownloadState: Equatable {
    case notDownloaded
    case downloading(progress: Double)
    case downloaded
    case error(String)
}

// MARK: - Kokoro Manager

@MainActor
final class KokoroManager: ObservableObject {

    static let shared = KokoroManager()

    @Published var downloadState: KokoroDownloadState = .notDownloaded
    @Published var selectedVoice: KokoroVoice = KokoroVoice.all[0]

    // Hugging Face URLs for the model files
    // Using kokoro-v0_19 (Apache 2.0)
    // GitHub Releases — direct binaries, no Git LFS
    private let modelURL  = URL(string: "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files/kokoro-v0_19.int8.onnx")!
    private let voicesURL = URL(string: "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files/voices.bin")!

    private var downloadTask: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?

    private init() {
        // Check if model already downloaded
        if modelFileExists && voicesFileExists {
            // Validate files are real binaries, not Git LFS pointer files
            // Real model is >50MB, real voices is >1MB
            let modelSize  = (try? FileManager.default.attributesOfItem(atPath: modelFilePath.path))?[.size] as? Int ?? 0
            let voicesSize = (try? FileManager.default.attributesOfItem(atPath: voicesFilePath.path))?[.size] as? Int ?? 0
            if modelSize > 50_000_000 && voicesSize > 1_000_000 {
                downloadState = .downloaded
            } else {
                // Corrupt/pointer files — delete and force re-download
                print("[KokoroManager] Existing files are corrupt (model: \(modelSize) bytes, voices: \(voicesSize) bytes). Deleting.")
                try? FileManager.default.removeItem(at: modelFilePath)
                try? FileManager.default.removeItem(at: voicesFilePath)
                downloadState = .notDownloaded
            }
        }
        // Restore selected voice
        if let saved = UserDefaults.standard.string(forKey: "kokoroSelectedVoice"),
           let voice = KokoroVoice.all.first(where: { $0.id == saved }) {
            selectedVoice = voice
        }
    }

    // MARK: - File locations

    var modelFilePath: URL {
        // Accept any of the known model filenames
        let names = ["kokoro-v0_19.onnx", "kokoro-q8.onnx", "model_q8.onnx", "kokoro-v0_19.int8.onnx"]
        for name in names {
            let path = documentsDirectory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: path.path) { return path }
        }
        return documentsDirectory.appendingPathComponent("kokoro-v0_19.onnx")
    }

    // All voices are in a single voices.bin file (NPZ format)
    var voicesFilePath: URL {
        documentsDirectory.appendingPathComponent("voices.bin")
    }

    func voiceFilePath(for voiceID: String) -> URL {
        // For compatibility — we use the single voices.bin
        voicesFilePath
    }

    var modelFileExists: Bool {
        let names = ["kokoro-v0_19.onnx", "kokoro-q8.onnx", "model_q8.onnx", "kokoro-v0_19.int8.onnx"]
        return names.contains { FileManager.default.fileExists(atPath: documentsDirectory.appendingPathComponent($0).path) }
    }

    func voiceFileExists(for voiceID: String) -> Bool {
        FileManager.default.fileExists(atPath: voicesFilePath.path)
    }

    var voicesFileExists: Bool {
        FileManager.default.fileExists(atPath: voicesFilePath.path)
    }

    private var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    var modelSizeString: String { "~305 MB · voices ~1 MB each" }

    // MARK: - Download

    func startDownload() {
        guard downloadState != .downloaded else { return }
        downloadState = .downloading(progress: 0)

        // Download model (80%) then voices.bin (20%)
        downloadFile(from: modelURL, to: modelFilePath, progressWeight: 0.80) { [weak self] success in
            guard let self = self, success else {
                self?.downloadState = .error("Model download failed. Check your connection.")
                return
            }
            self.downloadFile(from: self.voicesURL, to: self.voicesFilePath, progressWeight: 0.20) { [weak self] success2 in
                guard let self = self else { return }
                self.downloadState = success2 ? .downloaded : .error("Voices download failed")
            }
        }
    }

    func downloadVoiceIfNeeded(_ voice: KokoroVoice, completion: @escaping () -> Void) {
        completion() // voices.bin contains all voices
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        observation?.invalidate()
        // Clean up partial files
        try? FileManager.default.removeItem(at: modelFilePath)
        try? FileManager.default.removeItem(at: voicesFilePath)
        downloadState = .notDownloaded
    }

    func deleteModel() {
        cancelDownload()
        try? FileManager.default.removeItem(at: modelFilePath)
        try? FileManager.default.removeItem(at: voicesFilePath)
        downloadState = .notDownloaded
    }

    func selectVoice(_ voice: KokoroVoice) {
        selectedVoice = voice
        UserDefaults.standard.set(voice.id, forKey: "kokoroSelectedVoice")
    }

    // MARK: - Private download helper

    private func downloadFile(from url: URL, to destination: URL,
                               progressWeight: Double,
                               completion: @escaping (Bool) -> Void) {
        let task = URLSession.shared.downloadTask(with: url) { [weak self] tempURL, _, error in
            DispatchQueue.main.async {
                if let error = error {
                    if (error as NSError).code == NSURLErrorCancelled { return }
                    self?.downloadState = .error(error.localizedDescription)
                    completion(false)
                    return
                }
                guard let tempURL = tempURL else {
                    completion(false)
                    return
                }
                do {
                    if FileManager.default.fileExists(atPath: destination.path) {
                        try FileManager.default.removeItem(at: destination)
                    }
                    try FileManager.default.moveItem(at: tempURL, to: destination)
                    completion(true)
                } catch {
                    self?.downloadState = .error(error.localizedDescription)
                    completion(false)
                }
            }
        }

        observation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            DispatchQueue.main.async {
                self?.downloadState = .downloading(progress: progress.fractionCompleted * progressWeight)
            }
        }

        downloadTask = task
        task.resume()
    }
}
