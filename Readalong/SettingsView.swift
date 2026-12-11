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
    @ObservedObject private var kokoro = KokoroModel.shared
    @StateObject private var neuralTester = NeuralVoiceTester()
    @Environment(\.dismiss) private var dismiss
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var tester = VoiceTester()
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Voice type", selection: $settings.engine) {
                        Text("Natural (AI)").tag("kokoro")
                        Text("iPhone voices").tag("apple")
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(settings.engine == "kokoro"
                         ? "Natural voices are an AI model (Kokoro) that runs on your iPhone: free and offline after a one-time download."
                         : "Built-in iPhone voices. Instant, tiny, and work with any book.")
                }

                if settings.engine == "kokoro" { naturalSection } else { appleSection }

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
            .confirmationDialog("Delete the natural voice model?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    speech.stop()
                    settings.engine = "apple"
                    kokoro.deleteModel()
                }
            } message: {
                Text("This frees up storage. You can download it again any time.")
            }
        }
        .onAppear {
            voices = Voices.english()
            if settings.voiceID.isEmpty || !voices.contains(where: { $0.identifier == settings.voiceID }) {
                settings.voiceID = Voices.pick("")?.identifier ?? ""
            }
            if settings.engine == "kokoro" { kokoro.ensureLoaded() }
        }
        .onChange(of: settings.voiceID) { _, _ in speech.refreshIfPlaying() }
        .onChange(of: settings.kokoroVoice) { _, _ in speech.refreshIfPlaying() }
        .onChange(of: settings.engine) { _, new in
            if new == "kokoro" { kokoro.ensureLoaded() }
            speech.refreshIfPlaying()
        }
    }

    @ViewBuilder private var naturalSection: some View {
        Section {
            switch kokoro.state {
            case .missing:
                Text("Download the natural voices once (about 100–200 MB). Use Wi-Fi. After that they work offline.")
                Button("Download natural voices") { kokoro.download() }
            case .downloading(let p):
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: p)
                    Text(kokoro.totalMB > 0
                         ? String(format: "%.0f of %.0f MB", kokoro.downloadedMB, kokoro.totalMB)
                         : String(format: "%.0f MB", kokoro.downloadedMB))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("Cancel download", role: .cancel) { kokoro.cancelDownload() }
            case .downloaded, .preparing:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Getting the voices ready…")
                }
            case .failed(let msg):
                Text(msg).foregroundStyle(Theme.bad)
                Button("Try again") { kokoro.retry() }
            case .ready:
                Picker("Voice", selection: $settings.kokoroVoice) {
                    ForEach(["American", "British", "Other"], id: \.self) { accent in
                        let vs = kokoro.voices.filter { $0.accent == accent }
                        if !vs.isEmpty {
                            Section(accent) {
                                ForEach(vs) { v in Text(v.label).tag(v.id) }
                            }
                        }
                    }
                }
                .pickerStyle(.navigationLink)
                Button(neuralTester.busy ? "Preparing sample…" : "Test this voice") {
                    neuralTester.say(voice: settings.kokoroVoice, rate: settings.rate)
                }
                .disabled(neuralTester.busy)
                Button("Delete voice model", role: .destructive) { confirmDelete = true }
            }
        } header: {
            Text("Natural voice")
        } footer: {
            if kokoro.state == .ready {
                Text("Heart, Bella and Michael (American) or Emma and George (British) are good places to start.")
            }
        }
    }

    @ViewBuilder private var appleSection: some View {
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
            Text("iPhone voice")
        } footer: {
            if !voices.contains(where: { Voices.group($0) == .best }) {
                Text("For much better voices, download one marked Enhanced or Premium under Settings → Accessibility → Spoken Content → Voices → English, then reopen this app.")
            }
        }
    }
}
