import Foundation
import CryptoKit
import AVFoundation
import MediaPipeTasksAudio

struct NeuralWord {
    let word: String
    let startChar: Int
    let endChar: Int
    let start: Double
    let end: Double
}

struct NeuralAudio {
    let samples: [Float]
    let sampleRate: Int
    let words: [NeuralWord]
}

struct NeuralVoice: Identifiable, Hashable {
    let id: String
    let displayName: String
    let locale: String

    /// "af_heart" -> "Heart", accent "American", gender "female"
    var name: String {
        let stem = id.split(separator: "_").dropFirst().joined(separator: " ")
        return stem.isEmpty ? displayName : stem.capitalized
    }

    var accent: String {
        switch id.first {
        case "a": return "American"
        case "b": return "British"
        default: return "Other"
        }
    }

    var gender: String {
        guard id.count > 1 else { return "" }
        let c = id[id.index(after: id.startIndex)]
        return c == "f" ? "female" : c == "m" ? "male" : ""
    }

    var label: String { gender.isEmpty ? name : "\(name) (\(gender))" }
}

enum KokoroError: LocalizedError {
    case notLoaded
    case badDownload

    var errorDescription: String? {
        switch self {
        case .notLoaded: return "The natural voice model isn't loaded."
        case .badDownload: return "The download didn't finish correctly. Please try again on Wi-Fi."
        }
    }
}

/// Owns the MediaPipe Kokoro text-to-speech engine off the main thread.
actor KokoroEngine {
    private var tts: TextToSpeech?

    func load(path: String) throws -> [NeuralVoice] {
        tts?.cancel()
        tts = nil
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("kokoro_cache", isDirectory: true)
        if let cacheDir {
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        }
        let options = TextToSpeechOptions(
            baseOptions: TTSBaseOptions(modelAssetPath: path, delegate: .cpu),
            defaultVoiceId: nil,
            defaultLocale: nil,
            speakingRate: 1.0,
            targetBucket: 0,
            cacheDirectory: cacheDir?.path
        )
        let engine = try TextToSpeech(options: options)
        let voices = try engine.listVoices().map {
            NeuralVoice(id: $0.voiceId, displayName: $0.displayName, locale: $0.locale)
        }
        tts = engine
        return voices
    }

    func unload() {
        tts?.cancel()
        tts = nil
    }

    func synthesize(_ text: String, voice: String) async throws -> NeuralAudio {
        guard let engine = tts else { throw KokoroError.notLoaded }
        let options = SynthesisOptions(voiceId: voice, locale: nil)
        let result = try await withTaskCancellationHandler {
            try await engine.synthesizeAsync(text, options: options)
        } onCancel: {
            engine.cancel()
        }
        let words = result.wordTimestamps.map {
            NeuralWord(word: $0.word, startChar: $0.startChar, endChar: $0.endChar,
                       start: Double($0.startSec), end: Double($0.endSec))
        }
        return NeuralAudio(samples: result.samples, sampleRate: result.sampleRateHz, words: words)
    }
}

/// Downloads, verifies and loads the Kokoro voice model; publishes its state for the UI.
@MainActor
final class KokoroModel: NSObject, ObservableObject {
    static let shared = KokoroModel()

    enum State: Equatable {
        case missing
        case downloaded
        case downloading(Double)
        case preparing
        case ready
        case failed(String)
    }

    @Published private(set) var state: State = .missing
    @Published private(set) var voices: [NeuralVoice] = []
    @Published private(set) var downloadedMB: Double = 0
    @Published private(set) var totalMB: Double = 0

    let engine = KokoroEngine()
    private var session: URLSession?

    nonisolated static let remote = URL(string: "https://huggingface.co/litert-community/Kokoro-82M/resolve/bf1c2405642aa310bd210205c22d3ae1abc253fb/kokoro_int8_fp16.litertlm")!
    nonisolated static let sha256 = "e7b931ee5d4b7104012a838c9eee240d19ea69cb3ca269041a3274f83dbb7fa1"

    nonisolated static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Readalong/models", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("kokoro_int8_fp16.litertlm")
    }

    private override init() {
        super.init()
        if FileManager.default.fileExists(atPath: Self.fileURL.path) {
            state = .downloaded
        }
    }

    var isReady: Bool { state == .ready }

    /// Loads the model if it is on the phone but not in memory yet.
    func ensureLoaded() {
        if state == .downloaded { Task { await prepare() } }
    }

    func retry() {
        if FileManager.default.fileExists(atPath: Self.fileURL.path) {
            Task { await prepare() }
        } else {
            download()
        }
    }

    func download() {
        if case .downloading = state { return }
        state = .downloading(0)
        downloadedMB = 0
        totalMB = 0
        let s = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        session = s
        s.downloadTask(with: Self.remote).resume()
    }

    func cancelDownload() {
        session?.invalidateAndCancel()
        session = nil
        state = FileManager.default.fileExists(atPath: Self.fileURL.path) ? .downloaded : .missing
    }

    func deleteModel() {
        Task {
            await engine.unload()
            try? FileManager.default.removeItem(at: Self.fileURL)
            voices = []
            state = .missing
        }
    }

    private func prepare() async {
        state = .preparing
        do {
            let all = try await engine.load(path: Self.fileURL.path)
            let english = all.filter { $0.locale.lowercased().hasPrefix("en") || $0.id.hasPrefix("a") || $0.id.hasPrefix("b") }
            voices = (english.isEmpty ? all : english).sorted { ($0.accent, $0.name) < ($1.accent, $1.name) }
            state = .ready
        } catch {
            state = .failed("Couldn't load the natural voices: \(error.localizedDescription)")
        }
    }

    fileprivate func progress(written: Int64, total: Int64) {
        guard case .downloading = state else { return }
        downloadedMB = Double(written) / 1_048_576
        totalMB = total > 0 ? Double(total) / 1_048_576 : 0
        state = .downloading(total > 0 ? Double(written) / Double(total) : 0)
    }

    fileprivate func finished(ok: Bool, message: String?) {
        session?.finishTasksAndInvalidate()
        session = nil
        if ok {
            Task { await prepare() }
        } else {
            state = .failed(message ?? KokoroError.badDownload.localizedDescription)
        }
    }

    nonisolated static func fileHash(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        while true {
            let chunk = h.readData(ofLength: 4 * 1_048_576)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension KokoroModel: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                                totalBytesExpectedToWrite: Int64) {
        Task { @MainActor in self.progress(written: totalBytesWritten, total: totalBytesExpectedToWrite) }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        // The temporary file disappears when this method returns, so verify and move it now.
        let dest = KokoroModel.fileURL
        var ok = false
        if KokoroModel.fileHash(location) == KokoroModel.sha256 {
            try? FileManager.default.removeItem(at: dest)
            ok = (try? FileManager.default.moveItem(at: location, to: dest)) != nil
        }
        Task { @MainActor in self.finished(ok: ok, message: nil) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        Task { @MainActor in self.finished(ok: false, message: "Download failed: \(error.localizedDescription)") }
    }
}

/// Plays a short sample of a natural voice in Settings.
@MainActor
final class NeuralVoiceTester: ObservableObject {
    @Published var busy = false
    private var player: AVAudioPlayer?

    func say(voice: String, rate: Double) {
        busy = true
        Task {
            defer { busy = false }
            guard let a = try? await KokoroModel.shared.engine.synthesize(
                "Hi. This is how your book will sound. Happy reading.", voice: voice) else { return }
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [])
            try? AVAudioSession.sharedInstance().setActive(true)
            player = try? AVAudioPlayer(data: Self.wav(a.samples, rate: a.sampleRate))
            player?.enableRate = true
            player?.rate = Float(rate)
            player?.play()
        }
    }

    static func wav(_ samples: [Float], rate: Int) -> Data {
        let r = UInt32(rate > 0 ? rate : 24_000)
        let dataSize = UInt32(samples.count * 2)
        var d = Data(capacity: Int(44 + dataSize))
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataSize)
        d.append(contentsOf: Array("WAVE".utf8)); d.append(contentsOf: Array("fmt ".utf8))
        u32(16); u16(1); u16(1); u32(r); u32(r * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataSize)
        for s in samples {
            let v = Int16(max(-1, min(1, s.isFinite ? s : 0)) * 32767)
            withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) }
        }
        return d
    }
}
