import SwiftUI

// MARK: - Sleep Timer Sheet

struct SleepTimerSheet: View {
    @EnvironmentObject var timer: SleepTimerService
    @EnvironmentObject var player: AudioPlayerService
    @EnvironmentObject var library: DocumentLibrary
    @Environment(\.dismiss) var dismiss

    @State private var selectedMode: TimerMode = .minutes30
    @State private var customMinutes: Double = 25
    @State private var showCustom: Bool = false
    @State private var pulseRing: Bool = false

    private let presets: [TimerMode] = [
        .minutes5, .minutes10, .minutes15, .minutes20,
        .minutes30, .minutes45, .minutes60, .minutes90
    ]

    var body: some View {
        NavigationView {
            ZStack {
                Color.speakBG.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 28) {

                        // ── Active timer ring ──
                        if timer.isActive {
                            activeRingSection
                        }

                        // ── Preset grid ──
                        presetGridSection

                        // ── Custom duration ──
                        customDurationSection

                        // ── Options ──
                        optionsSection

                        // ── Session stats ──
                        if timer.sessionStartTime != nil {
                            sessionStatsSection
                        }

                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                }
            }
            .navigationTitle("Sleep Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if timer.isActive {
                        Button("Cancel Timer") {
                            timer.stop()
                        }
                        .foregroundColor(.red)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.speakAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            selectedMode = timer.mode == .off ? .minutes30 : timer.mode
            customMinutes = timer.customMinutes
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                pulseRing = true
            }
        }
    }

    // MARK: - Active Ring

    var activeRingSection: some View {
        VStack(spacing: 20) {
            ZStack {
                // Track ring
                Circle()
                    .stroke(Color.speakSurface, lineWidth: 10)
                    .frame(width: 160, height: 160)

                // Progress ring
                Circle()
                    .trim(from: 0, to: CGFloat(1.0 - timer.progress))
                    .stroke(
                        timer.isFadingOut
                            ? Color.red
                            : Color.speakAccent,
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .frame(width: 160, height: 160)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: timer.remainingSeconds)
                    .scaleEffect(timer.isFadingOut && pulseRing ? 1.04 : 1.0)

                // Center text
                VStack(spacing: 4) {
                    Image(systemName: timer.isFadingOut ? "moon.zzz.fill" : "moon.fill")
                        .font(.system(size: 20))
                        .foregroundColor(timer.isFadingOut ? .red : .speakAccent)
                    Text(timer.displayTime)
                        .font(.system(.title, design: .monospaced).bold())
                        .foregroundColor(.speakText)
                    Text("remaining")
                        .font(.caption2)
                        .foregroundColor(.speakSubtext)
                }
            }

            // Fade warning
            if timer.isFadingOut {
                HStack(spacing: 6) {
                    Image(systemName: "speaker.wave.1.fill")
                        .foregroundColor(.red)
                    Text("Fading out in \(Int(timer.remainingSeconds))s…")
                        .font(.caption.bold())
                        .foregroundColor(.red)
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Color.red.opacity(0.12).cornerRadius(20))
            }

            // Extend button
            Button {
                timer.extend(by: 5)
            } label: {
                Label("Add 5 Minutes", systemImage: "plus.circle.fill")
                    .font(.subheadline.bold())
                    .foregroundColor(.speakAccent)
                    .padding(.horizontal, 24).padding(.vertical, 12)
                    .background(Color.speakAccent.opacity(0.15).cornerRadius(12))
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: - Preset Grid

    var presetGridSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Quick Set", icon: "bolt.fill")

            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                ForEach(presets) { mode in
                    presetButton(mode)
                }
            }
        }
    }

    func presetButton(_ mode: TimerMode) -> some View {
        let isSelected = !timer.isActive
            ? selectedMode == mode
            : timer.mode == mode

        return Button {
            selectedMode = mode
            showCustom = false
            timer.start(mode: mode)
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 14))
                    .foregroundColor(isSelected ? .white : .speakAccent)
                Text(mode.rawValue)
                    .font(.system(.caption, design: .rounded).bold())
                    .foregroundColor(isSelected ? .white : .speakText)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                isSelected
                    ? Color.speakAccent
                    : Color.speakSurface
            )
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.clear : Color.speakSurface, lineWidth: 1)
            )
            .shadow(color: isSelected ? Color.speakAccent.opacity(0.35) : .clear, radius: 8)
        }
        .scaleEffect(isSelected ? 1.03 : 1.0)
        .animation(.spring(response: 0.25), value: isSelected)
    }

    // MARK: - Custom Duration

    var customDurationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Custom Duration", icon: "slider.horizontal.3")

            VStack(spacing: 14) {
                // Duration display
                HStack {
                    Text("Duration")
                        .font(.subheadline).foregroundColor(.speakSubtext)
                    Spacer()
                    Text("\(Int(customMinutes)) min")
                        .font(.system(.title3, design: .monospaced).bold())
                        .foregroundColor(.speakAccent)
                }

                // Slider
                Slider(value: $customMinutes, in: 1...180, step: 1)
                    .accentColor(.speakAccent)
                    .onChange(of: customMinutes) { _, _ in
                        timer.customMinutes = customMinutes
                    }

                // Tick marks
                HStack {
                    Text("1 min").font(.caption2).foregroundColor(.speakSubtext)
                    Spacer()
                    Text("1 hr").font(.caption2).foregroundColor(.speakSubtext)
                    Spacer()
                    Text("3 hr").font(.caption2).foregroundColor(.speakSubtext)
                }

                // Start custom button
                Button {
                    timer.startCustom(minutes: customMinutes)
                    selectedMode = .custom
                } label: {
                    Text("Start \(Int(customMinutes)) Minute Timer")
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            LinearGradient(
                                colors: [Color.speakAccent, Color.speakAccent.opacity(0.7)],
                                startPoint: .leading, endPoint: .trailing
                            )
                        )
                        .cornerRadius(14)
                }
            }
            .padding(16)
            .background(Color.speakCard.cornerRadius(16))
        }
    }

    // MARK: - Options

    var optionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Options", icon: "gearshape")

            VStack(spacing: 0) {
                Toggle(isOn: $timer.fadeOutEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Fade Out Audio")
                            .font(.subheadline).foregroundColor(.speakText)
                        Text("Gradually lower volume in the last 30 seconds")
                            .font(.caption).foregroundColor(.speakSubtext)
                    }
                }
                .tint(.speakAccent)
                .padding(16)

                Divider().background(Color.speakSurface).padding(.horizontal, 16)

                // End of sentence toggle (visual feedback only - hooks into player via onExpire)
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Pause at End")
                            .font(.subheadline).foregroundColor(.speakText)
                        Text("Timer stops playback when it reaches zero")
                            .font(.caption).foregroundColor(.speakSubtext)
                    }
                    Spacer()
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.speakAccent)
                }
                .padding(16)
            }
            .background(Color.speakCard.cornerRadius(16))
        }
    }

    // MARK: - Session Stats

    var sessionStatsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("This Session", icon: "chart.bar.fill")

            HStack(spacing: 12) {
                statTile(
                    value: timer.sessionDuration,
                    label: "Listening Time",
                    icon: "clock.fill",
                    color: .speakAccent
                )
                statTile(
                    value: "\(library.currentDocument?.currentWordIndex ?? 0)",
                    label: "Words Read",
                    icon: "text.word.spacing",
                    color: .blue
                )
                statTile(
                    value: {
                        let pct = Int((library.currentDocument?.readingProgress ?? 0) * 100)
                        return "\(pct)%"
                    }(),
                    label: "Progress",
                    icon: "chart.pie.fill",
                    color: .green
                )
            }
        }
    }

    func statTile(value: String, label: String, icon: String, color: Color) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(color)
            Text(value)
                .font(.system(.headline, design: .monospaced).bold())
                .foregroundColor(.speakText)
            Text(label)
                .font(.caption2)
                .foregroundColor(.speakSubtext)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color.speakCard.cornerRadius(14))
    }

    func sectionHeader(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundColor(.speakAccent)
            Text(title.uppercased())
                .font(.caption.bold())
                .foregroundColor(.speakSubtext)
                .tracking(1.2)
        }
    }
}
