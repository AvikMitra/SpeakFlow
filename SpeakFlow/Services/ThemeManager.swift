import SwiftUI
import Combine

class ThemeManager: ObservableObject {
    @Published var current: ReadingTheme = .dark {
        didSet { save() }
    }

    init() { load() }

    private func save() {
        UserDefaults.standard.set(current.rawValue, forKey: "speakflow_theme")
    }
    private func load() {
        if let raw = UserDefaults.standard.string(forKey: "speakflow_theme"),
           let theme = ReadingTheme(rawValue: raw) {
            current = theme
        }
    }
}
