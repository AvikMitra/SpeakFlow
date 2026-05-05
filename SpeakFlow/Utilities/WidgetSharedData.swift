import Foundation
import WidgetKit

struct WidgetSharedData {
    static let suiteName = "group.com.avikmitra.speakflow"

    static func save(title: String, author: String,
                     progress: Double, wordIndex: Int, totalWords: Int) {
        // Guard: App Group may not be configured — use standard defaults as fallback
        let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
        defaults.set(title,      forKey: "widget_title")
        defaults.set(author,     forKey: "widget_author")
        defaults.set(progress,   forKey: "widget_progress")
        defaults.set(wordIndex,  forKey: "widget_wordIndex")
        defaults.set(totalWords, forKey: "widget_totalWords")
        // Only reload widget if App Group is properly configured
        if UserDefaults(suiteName: suiteName) != nil {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    static func load() -> (title: String, author: String,
                           progress: Double, wordIndex: Int, totalWords: Int) {
        let d = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
        return (
            title:      d.string(forKey:  "widget_title")      ?? "SpeakFlow",
            author:     d.string(forKey:  "widget_author")     ?? "Open a book to start",
            progress:   d.double(forKey:  "widget_progress"),
            wordIndex:  d.integer(forKey: "widget_wordIndex"),
            totalWords: d.integer(forKey: "widget_totalWords")
        )
    }
}
