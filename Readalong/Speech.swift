import AVFoundation
import MediaPlayer

enum VoiceGroup: Int, CaseIterable {
    case best, standard, retro, novelty

    var title: String {
        switch self {
        case .best: return "Best for reading"
        case .standard: return "Standard"
        case .retro: return "Retro computer"
        case .novelty: return "Novelty (just for fun)"
        }
    }
}

enum Voices {
    static let retroNames = ["Fred", "Junior", "Kathy", "Ralph", "Eddy", "Flo", "Grandma", "Grandpa", "Reed", "Rocko", "Sandy", "Shelley"]
    static let noveltyNames: Set<String> = ["Albert", "Bad News", "Bahh", "Bells", "Boing", "Bubbles", "Cellos", "Good News",
                                            "Jester", "Organ", "Superstar", "Trinoids", "Whisper", "Wobble", "Zarvox"]

    static func group(_ v: AVSpeechSynthesisVoice) -> VoiceGroup {
        if v.voiceTraits.contains(.isNoveltyVoice) || noveltyNames.contains(v.name) { return .novelty }
        if retroNames.contains(where: { v.name.hasPrefix($0) }) || v.identifier.lowercased().contains("eloquence") { return .retro }
        if v.quality == .premium || v.quality == .enhanced { return .best }
        return .standard
    }

    private static func rank(_ v: AVSpeechSynthesisVoice) -> Int {
        v.quality == .premium ? 0 : v.quality == .enhanced ? 1 : 2
    }

    static func english() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isPersonalVoice) }
            .sorted { a, b in
                let ga = group(a).rawValue, gb = group(b).rawValue
                if ga != gb { return ga < gb }
                if rank(a) != rank(b) { return rank(a) < rank(b) }
                return a.name < b.name
            }
    }

    static func label(_ v: AVSpeechSynthesisVoice) -> String {
        var s = v.name
        if v.quality == .premium { s += " · Premium" } else if v.quality == .enhanced { s += " · Enhanced" }
        return s + " (\(v.language))"
    }

    static func pick(_ id: String) -> AVSpeechSynthesisVoice? {
        if !id.isEmpty, let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        let all = english()
        return all.first { group($0) == .best } ?? AVSpeechSynthesisVoice(language: "en-US") ?? all.first
    }

    /// Maps a 0.6x–2x multiplier onto AVSpeech's rate scale (0.5 is normal).
    static func avRate(_ m: Double) -> Float {
        let r = Float(0.5 + (m - 1) * 0.25)
        return min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, r))
    }
}

@MainActor
final class SpeechController: NSObject, ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var sentence = 0
    @Published private(set) var word: NSRange?
    @Published private(set) var reachedEnd = false

    private(set) var sentences: [String] = []
    private var title = ""
    private let synth = AVSpeechSynthesizer()
    private var queue: [AVSpeechUtterance] = []
    private var ids: [ObjectIdentifier: Int] = [:]
    private var lastIndex = -1

    override init() {
        super.init()
        synth.delegate = self
        setupRemote()
    }

    func load(_ s: [String], start: Int, title: String) {
        stop()
        sentences = s
        sentence = min(max(0, start), max(0, s.count - 1))
        self.title = title
        reachedEnd = false
        word = nil
    }

    func play(from i: Int? = nil) {
        guard !sentences.isEmpty else { return }
        let start = min(max(0, i ?? sentence), sentences.count - 1)
        stopSynth()
        sentence = start
        word = nil
        reachedEnd = false

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)

        let voice = Voices.pick(Settings.shared.voiceID)
        let rate = Voices.avRate(Settings.shared.rate)
        for k in start..<sentences.count {
            let u = AVSpeechUtterance(string: sentences[k])
            u.voice = voice
            u.rate = rate
            u.postUtteranceDelay = 0.04
            queue.append(u)
            ids[ObjectIdentifier(u)] = k
            synth.speak(u)
        }
        lastIndex = sentences.count - 1
        isPlaying = true
        Streak.touch()
        updateNowPlaying()
    }

    func pause() {
        stopSynth()
        isPlaying = false
        word = nil
        updateNowPlaying()
    }

    func toggle() { isPlaying ? pause() : play() }

    func jump(to i: Int) {
        guard !sentences.isEmpty else { return }
        let c = min(max(0, i), sentences.count - 1)
        if isPlaying {
            play(from: c)
        } else {
            sentence = c
            word = nil
            reachedEnd = false
        }
    }

    /// Restart the current sentence so new voice or speed settings apply.
    func refreshIfPlaying() { if isPlaying { play(from: sentence) } }

    func stop() {
        stopSynth()
        isPlaying = false
        word = nil
    }

    private func stopSynth() {
        ids.removeAll()
        queue.removeAll()
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
    }

    fileprivate func started(_ id: ObjectIdentifier) {
        guard let i = ids[id] else { return }
        sentence = i
        word = nil
    }

    fileprivate func spoke(_ id: ObjectIdentifier, range: NSRange) {
        guard let i = ids[id] else { return }
        sentence = i
        word = range
    }

    fileprivate func finished(_ id: ObjectIdentifier) {
        guard let i = ids[id], i == lastIndex else { return }
        ids.removeAll()
        queue.removeAll()
        isPlaying = false
        word = nil
        reachedEnd = true
        updateNowPlaying()
    }

    private func setupRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
    }

    private func updateNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: "Readalong",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
    }
}

extension SpeechController: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.started(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       willSpeakRangeOfSpeechString characterRange: NSRange,
                                       utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.spoke(id, range: characterRange) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }
}
