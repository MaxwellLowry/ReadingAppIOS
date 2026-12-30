import SwiftUI

struct QuizContext: Identifiable {
    let id = UUID()
    let title: String
    let text: String
}

struct ReaderView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var speech: SpeechController
    @ObservedObject private var settings = Settings.shared
    @Environment(\.dismiss) private var dismiss

    let bookID: String

    @State private var book: Book?
    @State private var prog: BookProgress?
    @State private var paras: [[String]] = []
    @State private var flat: [String] = []
    @State private var showSettings = false
    @State private var showSpeed = false
    @State private var quiz: QuizContext?
    @State private var toast: String?

    private let rates: [Double] = [0.8, 1, 1.25, 1.5, 1.75, 2]

    var body: some View {
        Group {
            if let book, let prog {
                ZStack(alignment: .bottom) {
                    ReaderTextView(contentID: "\(book.id)#\(prog.section)",
                                   title: book.sections[prog.section].title,
                                   paragraphs: paras,
                                   current: speech.sentence,
                                   word: speech.word,
                                   dim: speech.isPlaying,
                                   fontSize: CGFloat(settings.fontSize),
                                   onTap: { speech.jump(to: $0) })
                        .ignoresSafeArea(edges: .bottom)

                    VStack(spacing: 10) {
                        if let toast {
                            Text(toast)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .background(.regularMaterial, in: Capsule())
                                .transition(.opacity)
                        }
                        if showEndCard { endCard(book: book, prog: prog) }
                        playerBar
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .principal) { chapterMenu(book: book, prog: prog) }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            speech.stop()
                            showSpeed = true
                        } label: { Image(systemName: "bolt.fill") }
                            .accessibilityLabel("Speed read")
                        Button { finish() } label: { Image(systemName: "checkmark.circle") }
                            .accessibilityLabel("I finished this chapter")
                        Button { showSettings = true } label: { Image(systemName: "textformat.size") }
                            .accessibilityLabel("Reading settings")
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onDisappear {
            speech.stop()
            save()
        }
        .onChange(of: speech.sentence) { _, _ in save() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .fullScreenCover(isPresented: $showSpeed) {
            SpeedReadView(sentences: flat, start: speech.sentence) { s in
                speech.load(flat, start: s, title: book?.title ?? "")
                save()
            }
        }
        .fullScreenCover(item: $quiz) { ctx in
            QuizView(ctx: ctx) { kind, pct in
                if var p = prog {
                    if let kind, let pct { p.quizzes.append(QuizResult(date: Date(), kind: kind, pct: pct)) }
                    p.since = []
                    prog = p
                    store.update(p)
                }
                quiz = nil
                goNext(message: nil)
            }
        }
    }

    private var showEndCard: Bool {
        !flat.isEmpty && (speech.reachedEnd || (!speech.isPlaying && speech.sentence >= flat.count - 1))
    }

    private func chapterMenu(book: Book, prog: BookProgress) -> some View {
        Menu {
            ForEach(book.sections.indices, id: \.self) { i in
                Button {
                    speech.stop()
                    setSection(i)
                } label: {
                    if i == prog.section { Label(book.sections[i].title, systemImage: "checkmark") } else { Text(book.sections[i].title) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(book.sections[prog.section].title).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }
            .font(.headline)
            .foregroundStyle(.primary)
        }
    }

    private func endCard(book: Book, prog: BookProgress) -> some View {
        let left = settings.quizEvery - prog.since.count - (prog.since.contains(prog.section) ? 0 : 1)
        let note = prog.section == book.sections.count - 1 ? "Last chapter. A quiz comes next."
            : left <= 0 ? "A quick quiz comes next."
            : "\(left) more chapter\(left > 1 ? "s" : "") after this until your quiz."
        return VStack(spacing: 8) {
            Text("End of chapter").font(.headline)
            Text(note).font(.footnote).foregroundStyle(.secondary)
            Button("I finished this chapter") { finish() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 16)
    }

    private var playerBar: some View {
        HStack(spacing: 16) {
            Button(rateLabel) {
                let i = rates.firstIndex { $0 > settings.rate + 0.01 }
                settings.rate = rates[i ?? 0]
                speech.refreshIfPlaying()
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.white.opacity(0.15), in: Capsule())

            Button { speech.jump(to: speech.sentence - 1) } label: {
                Image(systemName: "backward.end.fill").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Previous sentence")

            Button { speech.toggle() } label: {
                Image(systemName: speech.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .frame(width: 64, height: 64)
                    .background(Theme.acc, in: Circle())
            }
            .accessibilityLabel(speech.isPlaying ? "Pause" : "Read aloud")

            Button { speech.jump(to: speech.sentence + 1) } label: {
                Image(systemName: "forward.end.fill").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Next sentence")

            Text(speech.preparingVoice ? "Loading voice…" : minutesLeft)
                .font(.caption)
                .opacity(0.85)
                .frame(minWidth: 64, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(Theme.field.ignoresSafeArea(edges: .bottom))
    }

    private var rateLabel: String {
        let r = settings.rate
        return (r == r.rounded() ? String(format: "%.0f", r) : String(format: "%g", (r * 100).rounded() / 100)) + "×"
    }

    private var minutesLeft: String {
        guard !flat.isEmpty else { return "" }
        let words = flat[min(speech.sentence, flat.count - 1)...].reduce(0) { $0 + TextUtil.wordCount($1) }
        return "\(max(1, Int((Double(words) / (165 * settings.rate)).rounded()))) min left"
    }

    // MARK: - Actions

    private func load() {
        guard book == nil, let b = store.book(bookID) else { return }
        book = b
        var p = store.progressFor(b)
        if p.section >= b.sections.count { p.section = 0 }
        prog = p
        setSection(p.section, sentence: p.sentence)
    }

    private func setSection(_ i: Int, sentence: Int = 0) {
        guard let b = book else { return }
        prog?.section = i
        prog?.sentence = sentence
        paras = TextUtil.paragraphs(b.sections[i].text).map { TextUtil.sentences($0) }
        flat = paras.flatMap { $0 }
        speech.load(flat, start: sentence, title: b.title)
        save()
    }

    private func save() {
        guard var p = prog, let b = book else { return }
        p.sentence = speech.sentence
        let within = flat.isEmpty ? 0 : Double(p.sentence) / Double(flat.count)
        p.fraction = max(p.fraction == 1 ? 1 : 0, (Double(p.section) + within) / Double(b.sections.count))
        prog = p
        store.update(p)
    }

    private func finish() {
        guard var p = prog, let b = book else { return }
        speech.stop()
        Streak.touch()
        if !p.done.contains(p.section) { p.done.append(p.section) }
        if !p.since.contains(p.section) { p.since.append(p.section) }
        prog = p
        store.update(p)
        let last = p.section == b.sections.count - 1
        if p.since.count >= settings.quizEvery || last {
            let secs = p.since.sorted()
            let first = b.sections[secs[0]].title
            let lastT = b.sections[secs[secs.count - 1]].title
            quiz = QuizContext(title: secs.count > 1 ? "\(first) to \(lastT)" : first,
                               text: secs.map { b.sections[$0].text }.joined(separator: "\n\n"))
        } else {
            let n = settings.quizEvery - p.since.count
            goNext(message: "Nice. \(n) more chapter\(n > 1 ? "s" : "") until your quiz.")
        }
    }

    private func goNext(message: String?) {
        guard let b = book, let p = prog else { return }
        if p.section < b.sections.count - 1 {
            setSection(p.section + 1)
            if let message { flash(message) }
        } else {
            var done = p
            done.fraction = 1
            prog = done
            store.update(done)
            flash("You finished the book!")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { dismiss() }
        }
    }

    private func flash(_ m: String) {
        withAnimation { toast = m }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            withAnimation { if toast == m { toast = nil } }
        }
    }
}
