import Foundation
import Combine
import SwiftUI

// MARK: - Timer Mode

enum TimerMode: String, CaseIterable, Identifiable {
    case off         = "Off"
    case minutes5    = "5 min"
    case minutes10   = "10 min"
    case minutes15   = "15 min"
    case minutes20   = "20 min"
    case minutes30   = "30 min"
    case minutes45   = "45 min"
    case minutes60   = "60 min"
    case minutes90   = "90 min"
    case custom      = "Custom"

    var id: String { rawValue }

    var seconds: TimeInterval? {
        switch self {
        case .off:        return nil
        case .minutes5:   return 5   * 60
        case .minutes10:  return 10  * 60
        case .minutes15:  return 15  * 60
        case .minutes20:  return 20  * 60
        case .minutes30:  return 30  * 60
        case .minutes45:  return 45  * 60
        case .minutes60:  return 60  * 60
        case .minutes90:  return 90  * 60
        case .custom:     return nil  // uses customSeconds
        }
    }

    var icon: String {
        switch self {
        case .off:     return "moon.zzz"
        case .custom:  return "slider.horizontal.3"
        default:       return "moon.fill"
        }
    }
}

// MARK: - Sleep Timer Service

class SleepTimerService: ObservableObject {

    // Published state
    @Published var isActive: Bool = false
    @Published var mode: TimerMode = .off
    @Published var remainingSeconds: TimeInterval = 0
    @Published var customMinutes: Double = 25      // default custom = 25 min
    @Published var fadeOutEnabled: Bool = true     // volume fade in last 30s

    // Session stats
    @Published var sessionWordsRead: Int = 0
    @Published var sessionStartTime: Date?

    private var cancellable: AnyCancellable?
    private var startingSeconds: TimeInterval = 0

    // Callback fired when timer expires
    var onExpire: (() -> Void)?

    // MARK: - Start

    func start(mode: TimerMode) {
        self.mode = mode
        let duration: TimeInterval
        if mode == .custom {
            duration = customMinutes * 60
        } else if let secs = mode.seconds {
            duration = secs
        } else {
            stop()
            return
        }
        startTimer(duration: duration)
    }

    func startCustom(minutes: Double) {
        customMinutes = minutes
        startTimer(duration: minutes * 60)
    }

    private func startTimer(duration: TimeInterval) {
        cancellable?.cancel()
        remainingSeconds = duration
        startingSeconds = duration
        isActive = true
        sessionStartTime = Date()

        cancellable = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.remainingSeconds -= 1
                if self.remainingSeconds <= 0 {
                    self.expire()
                }
            }
    }

    // MARK: - Extend

    func extend(by minutes: Double = 5) {
        guard isActive else { return }
        remainingSeconds += minutes * 60
    }

    // MARK: - Stop / Cancel

    func stop() {
        cancellable?.cancel()
        cancellable = nil
        isActive = false
        mode = .off
        remainingSeconds = 0
        sessionStartTime = nil
    }

    // MARK: - Expire

    private func expire() {
        cancellable?.cancel()
        cancellable = nil
        isActive = false
        onExpire?()
    }

    // MARK: - Progress

    var progress: Double {
        guard startingSeconds > 0 else { return 0 }
        return 1.0 - (remainingSeconds / startingSeconds)
    }

    var isFadingOut: Bool {
        isActive && fadeOutEnabled && remainingSeconds <= 30 && remainingSeconds > 0
    }

    // MARK: - Formatted display

    var displayTime: String {
        guard isActive else { return "Off" }
        let t = Int(remainingSeconds)
        let h = t / 3600
        let m = (t % 3600) / 60
        let s = t % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        } else {
            return String(format: "%d:%02d", m, s)
        }
    }

    var sessionDuration: String {
        guard let start = sessionStartTime else { return "0 min" }
        let elapsed = Int(-start.timeIntervalSinceNow)
        let m = elapsed / 60
        let s = elapsed % 60
        return m > 0 ? "\(m)m \(s)s" : "\(s)s"
    }
}
