import SwiftUI

/// One word at a time, held in the same spot, with a highlighted "pivot" letter.
struct SpeedReadView: View {
    private struct Word {
        let text: String
        let sentence: Int
    }

    private let words: [Word]
    private let onClose: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("wpm") private var wpm = 300.0
    @State private var index: Int
    @State private var playing = false
    @State private var runner: Task<Void, Never>?

    init(sentences: [String], start: Int, onClose: @escaping (Int) -> Void) {
        let all = sentences.enumerated().flatMap { i, s in
            s.split(whereSeparator: { $0.isWhitespace }).map { Word(text: String($0), sentence: i) }
        }
        words = all
        self.onClose = onClose
        _index = State(initialValue: all.firstIndex { $0.sentence >= start } ?? 0)
    }

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Button("Done") { close() }.font(.headline)
                Spacer()
                Text(timeLeft).font(.caption).foregroundStyle(.secondary)
            }

            VStack(spacing: 14) {
                Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 2, height: 18)
                GeometryReader { geo in wordView(width: geo.size.width) }
                    .frame(height: 70)
                Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 2, height: 18)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { toggle() }

            Text(playing ? "Tap the word to pause" : "Tap the word to start")
                .font(.footnote).foregroundStyle(.secondary)

            ProgressView(value: Double(index + 1), total: Double(max(1, words.count)))
                .tint(Theme.acc)

            HStack(spacing: 40) {
                Button { backSentence() } label: {
                    Image(systemName: "backward.end.fill").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Back one sentence")
                Button { toggle() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.title)
                        .foregroundStyle(.white)
                        .frame(width: 72, height: 72)
                        .background(Theme.acc, in: Circle())
                }
                .accessibilityLabel(playing ? "Pause" : "Start")
                Button { forwardSentence() } label: {
                    Image(systemName: "forward.end.fill").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Forward one sentence")
            }

            VStack(spacing: 4) {
                Text("\(Int(wpm)) words per minute").font(.subheadline.weight(.semibold))
                Slider(value: $wpm, in: 150...800, step: 25)
            }
        }
        .padding(20)
        .background(Color(.systemBackground).ignoresSafeArea())
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            pause()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { pause() }
        }
    }

    private func wordView(width: CGFloat) -> some View {
        let chars = Array(words.isEmpty ? "" : words[index].text)
        let p = chars.isEmpty ? 0 : min(pivot(chars.count), chars.count - 1)
        let before = String(chars.prefix(p))
        let mid = chars.isEmpty ? "" : String(chars[p])
        let after = chars.isEmpty ? "" : String(chars.dropFirst(p + 1))
        // Monospaced letters are about 0.62 of the font size wide; shrink long words to fit.
        let side = CGFloat(max(before.count, after.count)) + 0.5
        let size = min(44, width / 2 / (side * 0.62))
        let letter = size * 0.62
        let half = max(0, (width - letter) / 2)
        return HStack(spacing: 0) {
            Text(before).lineLimit(1).minimumScaleFactor(0.5).frame(width: half, alignment: .trailing)
            Text(mid).foregroundStyle(Theme.acc).frame(width: letter)
            Text(after).lineLimit(1).minimumScaleFactor(0.5).frame(width: half, alignment: .leading)
        }
        .font(.system(size: size, weight: .semibold, design: .monospaced))
        .frame(height: 70)
    }

    /// The letter the eye should rest on, a bit left of centre.
    private func pivot(_ n: Int) -> Int {
        switch n {
        case ...1: return 0
        case 2...5: return 1
        case 6...9: return 2
        case 10...13: return 3
        default: return 4
        }
    }

    /// How long the current word stays up: longer for long words and punctuation.
    private func delay() -> Double {
        let w = words[index].text
        var d = 60 / wpm
        if w.count > 8 { d *= 1.3 }
        if let last = w.last(where: { !"\"'”’)]".contains($0) }) {
            if ".!?".contains(last) { d *= 2.2 } else if ",;:—".contains(last) { d *= 1.6 }
        }
        return d
    }

    private var timeLeft: String {
        let left = Double(max(0, words.count - index)) / wpm
        return left < 1 ? "under 1 min left" : "\(Int(left.rounded())) min left"
    }

    private func toggle() { playing ? pause() : play() }

    private func play() {
        guard !words.isEmpty else { return }
        if index >= words.count - 1 { index = 0 }
        playing = true
        Streak.touch()
        runner?.cancel()
        runner = Task { @MainActor in
            // A short beat so your eyes can find the spot.
            try? await Task.sleep(nanoseconds: 400_000_000)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(delay() * 1_000_000_000))
                if Task.isCancelled { return }
                if index >= words.count - 1 {
                    playing = false
                    return
                }
                index += 1
            }
        }
    }

    private func pause() {
        runner?.cancel()
        runner = nil
        playing = false
    }

    private func backSentence() {
        guard !words.isEmpty else { return }
        let s = words[index].sentence
        let startOfThis = words.firstIndex { $0.sentence == s } ?? 0
        if index > startOfThis {
            index = startOfThis
        } else if startOfThis > 0 {
            let prev = words[startOfThis - 1].sentence
            index = words.firstIndex { $0.sentence == prev } ?? 0
        }
    }

    private func forwardSentence() {
        guard !words.isEmpty else { return }
        let s = words[index].sentence
        index = words.firstIndex { $0.sentence > s } ?? words.count - 1
    }

    private func close() {
        pause()
        onClose(words.isEmpty ? 0 : words[index].sentence)
        dismiss()
    }
}
