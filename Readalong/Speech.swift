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
        if i == nil && usingNeural && neuralPaused {
            neuralPaused = false
            player.play()
            isPlaying = true
            Streak.touch()
            updateNowPlaying()
            return
        }
        let start = min(max(0, i ?? sentence), sentences.count - 1)
        stopSynth()
        sentence = start
        word = nil
        reachedEnd = false

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)

        if Settings.shared.engine == "kokoro" && KokoroModel.shared.isReady {
            if playNeural(from: start) { return }
        }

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
        if usingNeural {
            player.pause()
            neuralPaused = true
            isPlaying = false
            updateNowPlaying()
            return
        }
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
            stopSynth()
            sentence = c
            word = nil
            reachedEnd = false
        }
    }

    /// Apply new voice or speed settings. Speed changes on natural voices apply instantly.
    func refreshIfPlaying() {
        if usingNeural && Settings.shared.engine == "kokoro" && neuralVoice == Settings.shared.kokoroVoice {
            timePitch.rate = Float(Settings.shared.rate)
            return
        }
        if isPlaying {
            play(from: sentence)
        } else if usingNeural {
            stopSynth()
        }
    }

    func stop() {
        stopSynth()
        isPlaying = false
        word = nil
    }

    private func stopSynth() {
        ids.removeAll()
        queue.removeAll()
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
        stopNeural()
    }

    // MARK: - Natural voices (Kokoro)

    @Published private(set) var preparingVoice = false

    private let audioEngine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private var graphReady = false
    private var usingNeural = false
    private var neuralPaused = false
    private var neuralVoice = ""
    private var neuralToken = 0
    private var neuralTask: Task<Void, Never>?
    private var wordTimer: Timer?
    private var framesScheduled: AVAudioFramePosition = 0
    private let neuralRate: Double = 24_000

    private struct Chunk {
        let index: Int
        let start: AVAudioFramePosition
        let frames: AVAudioFramePosition
        let words: [NeuralWord]
        let ranges: [NSRange]
    }
    private var chunks: [Chunk] = []

    private func setupGraph() {
        guard !graphReady, let fmt = AVAudioFormat(standardFormatWithSampleRate: neuralRate, channels: 1) else { return }
        audioEngine.attach(player)
        audioEngine.attach(timePitch)
        audioEngine.connect(player, to: timePitch, format: fmt)
        audioEngine.connect(timePitch, to: audioEngine.mainMixerNode, format: fmt)
        graphReady = true
    }

    /// Returns false if the audio engine couldn't start (the caller then uses iPhone voices).
    private func playNeural(from start: Int) -> Bool {
        setupGraph()
        guard graphReady else { return false }
        timePitch.rate = Float(Settings.shared.rate)
        do {
            if !audioEngine.isRunning { try audioEngine.start() }
        } catch {
            return false
        }
        player.play()
        usingNeural = true
        neuralPaused = false
        preparingVoice = true
        neuralVoice = Settings.shared.kokoroVoice
        lastIndex = sentences.count - 1
        isPlaying = true
        Streak.touch()
        updateNowPlaying()

        neuralToken += 1
        let token = neuralToken
        let voice = neuralVoice
        let list = sentences
        neuralTask = Task { [weak self] in
            for k in start..<list.count {
                // Stay about three sentences ahead of what is playing.
                while let s = self, s.neuralToken == token, s.chunks.filter({ $0.index >= s.sentence }).count >= 3 {
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    if Task.isCancelled { return }
                }
                if Task.isCancelled { return }
                do {
                    let audio = try await KokoroModel.shared.engine.synthesize(list[k], voice: voice)
                    guard let s = self, s.neuralToken == token, !Task.isCancelled else { return }
                    s.schedule(audio, index: k, isLast: k == list.count - 1, token: token)
                } catch {
                    if Task.isCancelled { return }
                    continue
                }
            }
        }

        wordTimer?.invalidate()
        wordTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickNeural() }
        }
        return true
    }

    private func stopNeural() {
        guard usingNeural || neuralTask != nil else { return }
        neuralToken += 1
        neuralTask?.cancel()
        neuralTask = nil
        wordTimer?.invalidate()
        wordTimer = nil
        if graphReady { player.stop() }
        chunks = []
        framesScheduled = 0
        usingNeural = false
        neuralPaused = false
        preparingVoice = false
    }

    private func schedule(_ a: NeuralAudio, index: Int, isLast: Bool, token: Int) {
        guard !a.samples.isEmpty, index < sentences.count else { return }
        let gap = Int(neuralRate * 0.12)
        let total = a.samples.count + gap
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: neuralRate, channels: 1),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(total)),
              let dst = buf.floatChannelData?[0] else { return }
        buf.frameLength = AVAudioFrameCount(total)
        a.samples.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { dst.update(from: base, count: a.samples.count) }
        }
        (dst + a.samples.count).update(repeating: 0, count: gap)

        let text = sentences[index]
        let words = a.words.isEmpty ? Self.estimateWords(text, seconds: Double(a.samples.count) / neuralRate) : a.words
        chunks.append(Chunk(index: index, start: framesScheduled, frames: AVAudioFramePosition(total),
                            words: words, ranges: Self.ranges(for: words, in: text)))
        framesScheduled += AVAudioFramePosition(total)
        player.scheduleBuffer(buf, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.neuralChunkDone(index: index, isLast: isLast, token: token) }
        }
    }

    private func neuralChunkDone(index: Int, isLast: Bool, token: Int) {
        guard token == neuralToken else { return }
        chunks.removeAll { $0.index < index }
        if isLast {
            stopNeural()
            isPlaying = false
            word = nil
            reachedEnd = true
            updateNowPlaying()
        }
    }

    private func tickNeural() {
        guard usingNeural, let nodeTime = player.lastRenderTime,
              let pt = player.playerTime(forNodeTime: nodeTime) else { return }
        let pos = pt.sampleTime
        guard let c = chunks.last(where: { $0.start <= pos }), pos < c.start + c.frames else { return }
        if preparingVoice { preparingVoice = false }
        if sentence != c.index {
            sentence = c.index
            word = nil
        }
        let t = Double(pos - c.start) / neuralRate
        if let i = c.words.lastIndex(where: { $0.start <= t }), i < c.ranges.count,
           c.ranges[i].location != NSNotFound, word != c.ranges[i] {
            word = c.ranges[i]
        }
    }

    /// Maps the model's word timings onto UTF-16 ranges inside the sentence.
    private static func ranges(for words: [NeuralWord], in text: String) -> [NSRange] {
        let ns = text as NSString
        var cursor = 0
        return words.map { w in
            if w.startChar >= 0, w.endChar <= ns.length, w.endChar > w.startChar {
                let r = NSRange(location: w.startChar, length: w.endChar - w.startChar)
                if ns.substring(with: r).caseInsensitiveCompare(w.word) == .orderedSame {
                    cursor = NSMaxRange(r)
                    return r
                }
            }
            let token = w.word.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
            guard !token.isEmpty, cursor < ns.length else { return NSRange(location: NSNotFound, length: 0) }
            let r = ns.range(of: token, options: .caseInsensitive, range: NSRange(location: cursor, length: ns.length - cursor))
            if r.location != NSNotFound { cursor = NSMaxRange(r) }
            return r
        }
    }

    /// Fallback timing when the model gives no word timestamps: spread words by length.
    private static func estimateWords(_ text: String, seconds: Double) -> [NeuralWord] {
        let ns = text as NSString
        let re = try? NSRegularExpression(pattern: #"\S+"#)
        let ms = re?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? []
        let totalChars = max(1, ms.reduce(0) { $0 + $1.range.length })
        var t = 0.0
        return ms.map { m in
            let d = seconds * Double(m.range.length) / Double(totalChars)
            defer { t += d }
            return NeuralWord(word: ns.substring(with: m.range), startChar: m.range.location,
                              endChar: NSMaxRange(m.range), start: t, end: t + d)
        }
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
