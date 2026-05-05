// MARK: - SpeakFlowWidget.swift
// Add this file to a NEW Widget Extension target in Xcode:
// File → New → Target → Widget Extension → name it "SpeakFlowWidget"
// Then add this file to that target (not the main SpeakFlow target).

import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Shared data bridge (App Group)
// Both app and widget read from the same UserDefaults suite.
// In Xcode: add App Group "group.com.avikmitra.speakflow" to both targets
// under Signing & Capabilities → + Capability → App Groups.


// MARK: - Widget Entry

struct SpeakFlowEntry: TimelineEntry {
    let date: Date
    let title: String
    let author: String
    let progress: Double
    let wordIndex: Int
    let totalWords: Int

    var estimatedMinutesLeft: Int {
        max(0, (totalWords - wordIndex) / 180)
    }
    var progressPercent: Int { Int(progress * 100) }
}

// MARK: - Provider

struct SpeakFlowProvider: TimelineProvider {
    func placeholder(in context: Context) -> SpeakFlowEntry {
        SpeakFlowEntry(date: Date(), title: "Loading…", author: "SpeakFlow",
                       progress: 0.4, wordIndex: 400, totalWords: 1000)
    }

    func getSnapshot(in context: Context, completion: @escaping (SpeakFlowEntry) -> Void) {
        let d = WidgetSharedData.load()
        completion(SpeakFlowEntry(date: Date(), title: d.title, author: d.author,
                                   progress: d.progress, wordIndex: d.wordIndex,
                                   totalWords: d.totalWords))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SpeakFlowEntry>) -> Void) {
        let d = WidgetSharedData.load()
        let entry = SpeakFlowEntry(date: Date(), title: d.title, author: d.author,
                                    progress: d.progress, wordIndex: d.wordIndex,
                                    totalWords: d.totalWords)
        // Refresh every 5 minutes
        let next = Calendar.current.date(byAdding: .minute, value: 5, to: Date())!
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

// MARK: - Small Widget View

struct SpeakFlowSmallWidget: View {
    let entry: SpeakFlowEntry

    var body: some View {
        ZStack {
            // Background
            LinearGradient(colors: [Color(hex: "#0F0F14")!, Color(hex: "#1A1025")!],
                           startPoint: .topLeading, endPoint: .bottomTrailing)

            VStack(alignment: .leading, spacing: 6) {
                // Icon + title
                HStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .font(.caption2.bold())
                        .foregroundColor(Color(hex: "#FF6B35")!)
                    Text("SpeakFlow")
                        .font(.caption2.bold())
                        .foregroundColor(Color(hex: "#8B8BA0")!)
                }

                Spacer()

                // Book title
                Text(entry.title)
                    .font(.system(.subheadline, design: .rounded).bold())
                    .foregroundColor(.white)
                    .lineLimit(2)

                Text(entry.author)
                    .font(.caption2)
                    .foregroundColor(Color(hex: "#8B8BA0")!)
                    .lineLimit(1)

                // Progress bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.15))
                        Capsule()
                            .fill(Color(hex: "#FF6B35")!)
                            .frame(width: geo.size.width * entry.progress)
                    }
                }
                .frame(height: 4)

                // Stats row
                HStack {
                    Text("\(entry.progressPercent)%")
                        .font(.caption2.bold())
                        .foregroundColor(Color(hex: "#FF6B35")!)
                    Spacer()
                    Text("\(entry.estimatedMinutesLeft)m left")
                        .font(.caption2)
                        .foregroundColor(Color(hex: "#8B8BA0")!)
                }
            }
            .padding(14)
        }
    }
}

// MARK: - Medium Widget View

struct SpeakFlowMediumWidget: View {
    let entry: SpeakFlowEntry

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#0F0F14")!, Color(hex: "#1A1025")!],
                           startPoint: .topLeading, endPoint: .bottomTrailing)

            HStack(spacing: 16) {
                // Left: cover art placeholder
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(LinearGradient(
                            colors: [Color(hex: "#FF6B35")!, Color(hex: "#C0392B")!],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        ))
                        .frame(width: 70, height: 70)
                    Image(systemName: "waveform")
                        .font(.title2).foregroundColor(.white.opacity(0.9))
                }

                // Right: info
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.title)
                        .font(.system(.headline, design: .rounded).bold())
                        .foregroundColor(.white).lineLimit(2)
                    Text(entry.author)
                        .font(.caption).foregroundColor(Color(hex: "#8B8BA0")!).lineLimit(1)

                    Spacer()

                    // Progress
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.15))
                            Capsule()
                                .fill(Color(hex: "#FF6B35")!)
                                .frame(width: geo.size.width * entry.progress)
                        }
                    }
                    .frame(height: 5)

                    HStack {
                        Text("\(entry.progressPercent)% complete")
                            .font(.caption2).foregroundColor(Color(hex: "#FF6B35")!)
                        Spacer()
                        Text("\(entry.estimatedMinutesLeft) min left")
                            .font(.caption2).foregroundColor(Color(hex: "#8B8BA0")!)
                    }
                }
            }
            .padding(16)
        }
    }
}

// MARK: - Lock Screen Widget (accessoryRectangular)

struct SpeakFlowLockWidget: View {
    let entry: SpeakFlowEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "waveform").font(.caption2)
                Text(entry.title).font(.caption.bold()).lineLimit(1)
            }
            .foregroundColor(.white)

            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.3))
                    Capsule().fill(Color.white).frame(width: geo.size.width * entry.progress)
                }
            }
            .frame(height: 3)

            Text("\(entry.progressPercent)% · \(entry.estimatedMinutesLeft) min left")
                .font(.caption2).foregroundColor(.white.opacity(0.7))
        }
    }
}

// MARK: - Widget Configuration

struct SpeakFlowWidget: Widget {
    let kind: String = "SpeakFlowWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SpeakFlowProvider()) { entry in
            SpeakFlowWidgetEntryView(entry: entry)
                .containerBackground(Color(hex: "#0F0F14")!, for: .widget)
        }
        .configurationDisplayName("SpeakFlow")
        .description("See your current book and reading progress.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct SpeakFlowWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    let entry: SpeakFlowEntry

    var body: some View {
        switch family {
        case .systemSmall:
            Link(destination: URL(string: "speakflow://open")!) {
                SpeakFlowSmallWidget(entry: entry)
            }
        case .systemMedium:
            Link(destination: URL(string: "speakflow://open")!) {
                SpeakFlowMediumWidget(entry: entry)
            }
        case .accessoryRectangular:
            SpeakFlowLockWidget(entry: entry)
        default:
            SpeakFlowSmallWidget(entry: entry)
        }
    }
}
