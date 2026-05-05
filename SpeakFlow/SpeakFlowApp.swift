import SwiftUI
import AVFoundation

@main
struct SpeakFlowApp: App {
    @StateObject private var library      = DocumentLibrary()
    @StateObject private var player       = AudioPlayerService()
    @StateObject private var sleepTimer   = SleepTimerService()
    @StateObject private var themeManager = ThemeManager()

    init() {
        setupAudioSession()
        // Wire callbacks once at init — never in onAppear which fires repeatedly
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(sleepTimer)
                .environmentObject(themeManager)
                .task {
                    // .task runs once when view first appears, not on every re-appear
                    wireSleepTimer()
                }
                .onOpenURL { url in
                    if url.host == "resume" { player.handleSiriResume() }
                }
        }
    }

    private func wireSleepTimer() {
        sleepTimer.onExpire = { [self] in player.pause() }
    }

    private func setupAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            // Use .playback category with .spokenAudio mode for TTS
            // allowBluetoothHFP removed - conflicts with spokenAudio on iOS 26
            // Bluetooth audio still works via the .playback category automatically
            try session.setCategory(.playback, mode: .spokenAudio, options: [.allowAirPlay])
            try session.setActive(true)
        } catch {
            // Retry without any options if initial setup fails
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
        }
    }
}
