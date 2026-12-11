import SwiftUI

@main
struct ReadalongApp: App {
    @StateObject private var store = Store()
    @StateObject private var speech = SpeechController()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(store)
                .environmentObject(speech)
                .tint(Theme.acc)
                .task {
                    if Settings.shared.engine == "kokoro" { KokoroModel.shared.ensureLoaded() }
                }
        }
    }
}
