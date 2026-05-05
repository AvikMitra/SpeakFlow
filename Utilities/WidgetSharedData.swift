import Foundation
import WidgetKit

// MARK: - Widget Shared Data
// Bridges the main app and the widget extension via a shared App Group.
// Both targets must have the App Group "group.com.avikmitra.speakflow"
// enabled under Signing & Capabilities.

struct WidgetSharedData {
    static let suiteName = "group.com.avikmitra.speakflow"

    static func save(title: String, author: String,
                     progress: Double, wordIndex: Int, totalWords: Int) {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return }
        defaults.set(title,      forKey: "widget_title")
        defaults.set(author,     forKey: "widget_author")
        defaults.set(progress,   forKey: "widget_progress")
        defaults.set(wordIndex,  forKey: "widget_wordIndex")
        defaults.set(totalWords, forKey: "widget_totalWords")
        // Tell the widget to refresh
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func load() -> (title: String, author: String,
                           progress: Double, wordIndex: Int, totalWords: Int) {
        let d = UserDefaults(suiteName: suiteName)
        return (
            title:      d?.string(forKey: "widget_title")       ?? "SpeakFlow",
            author:     d?.string(forKey: "widget_author")      ?? "Open a book to start",
            progress:   d?.double(forKey: "widget_progress")    ?? 0,
            wordIndex:  d?.integer(forKey: "widget_wordIndex")  ?? 0,
            totalWords: d?.integer(forKey: "widget_totalWords") ?? 1
        )
    }
}
