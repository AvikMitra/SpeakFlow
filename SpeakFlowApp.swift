import SwiftUI
import AVFoundation

@main
struct SpeakFlowApp: App {
    @StateObject private var library = DocumentLibrary()
    @StateObject private var player = AudioPlayerService()
    @StateObject private var sleepTimer = SleepTimerService()

    init() {
        setupAudioSession()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(sleepTimer)
                .onAppear { wireSleepTimer() }
        }
    }

    /// Connect the timer's expiry callback to the player
    private func wireSleepTimer() {
        sleepTimer.onExpire = { [self] in
            player.pause()
        }
    }

    private func setupAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.allowBluetooth, .allowAirPlay])
            try session.setActive(true)
        } catch {
            print("Audio session setup failed: \(error)")
        }
    }
}
