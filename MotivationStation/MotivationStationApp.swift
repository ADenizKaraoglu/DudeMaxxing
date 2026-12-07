import AVFoundation
import SwiftUI

@main
struct MotivationStationApp: App {
    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }

    var body: some Scene {
        WindowGroup {
            StationView()
                .preferredColorScheme(.dark)
        }
    }
}

extension Color {
    static let stationAccent = Color(red: 0.83, green: 0.93, blue: 0.46)
}
