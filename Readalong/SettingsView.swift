import SwiftUI
import AVFoundation

private final class VoiceTester {
    let synth = AVSpeechSynthesizer()

    func say(_ voiceID: String, rate: Double) {
        synth.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: "Hi. This is how your book will sound. Happy reading.")
        u.voice = Voices.pick(voiceID)
        u.rate = Voices.avRate(rate)
        synth.speak(u)
    }
}

struct SettingsView: View {
    @EnvironmentObject private var speech: SpeechController
    @ObservedObject private var settings = Settings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var tester = VoiceTester()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Voice", selection: $settings.voiceID) {
                        ForEach(VoiceGroup.allCases, id: \.self) { g in
                            let vs = voices.filter { Voices.group($0) == g }
                            if !vs.isEmpty {
                                Section(g.title) {
                                    ForEach(vs, id: \.identifier) { v in
                                        Text(Voices.label(v)).tag(v.identifier)
                                    }
                                }
                            }
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Button("Test this voice") { tester.say(settings.voiceID, rate: settings.rate) }
                } header: {
                    Text("Voice")
                } footer: {
                    if !voices.contains(where: { Voices.group($0) == .best }) {
                        Text("For much better voices, download one marked Enhanced or Premium under Settings → Accessibility → Spoken Content → Voices → English, then reopen this app.")
                    }
                }

                Section("Speed: \(String(format: "%.2f", settings.rate))×") {
                    Slider(value: $settings.rate, in: 0.6...2, step: 0.05) { editing in
                        if !editing { speech.refreshIfPlaying() }
                    }
                }

                Section("Text size") {
                    Slider(value: $settings.fontSize, in: 15...30, step: 1)
                    Text("The quick brown fox jumps over the lazy dog.")
                        .font(.system(size: settings.fontSize, design: .serif))
                }

                Section("Quizzes") {
                    Picker("Quiz me after every", selection: $settings.quizEvery) {
                        Text("chapter").tag(1)
                        Text("2 chapters").tag(2)
                        Text("3 chapters").tag(3)
                    }
                }
            }
            .navigationTitle("Reading settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .onAppear {
            voices = Voices.english()
            if settings.voiceID.isEmpty || !voices.contains(where: { $0.identifier == settings.voiceID }) {
                settings.voiceID = Voices.pick("")?.identifier ?? ""
            }
        }
        .onChange(of: settings.voiceID) { _, _ in speech.refreshIfPlaying() }
    }
}
