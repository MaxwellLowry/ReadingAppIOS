import SwiftUI

struct QuizView: View {
    let ctx: QuizContext
    /// kind and percent score, or nil when skipped
    var onDone: (String?, Int?) -> Void

    @State private var tab = 0
    @State private var items: [TextUtil.QuizItem] = []
    @State private var index = 0
    @State private var right = 0
    @State private var picked: Int?
    @State private var finished = false
    @State private var summary = ""
    @State private var keyPoints: [String] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Quick check").foregroundStyle(.secondary)
                    Text(ctx.title).font(.system(size: 32, weight: .bold))
                    Picker("Quiz type", selection: $tab) {
                        Text("Multiple choice").tag(0)
                        Text("Sum it up").tag(1)
                    }
                    .pickerStyle(.segmented)

                    if tab == 0 { multipleChoice } else { summaryView }
                }
                .padding(20)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Skip") { onDone(nil, nil) }
                }
            }
        }
        .onAppear { if items.isEmpty { items = TextUtil.freeQuiz(ctx.text) } }
    }

    @ViewBuilder private var multipleChoice: some View {
        if items.isEmpty {
            Text("This chapter is too short for questions. Try “Sum it up” instead.")
                .foregroundStyle(.secondary)
        } else if finished {
            let pct = Int((Double(right) / Double(items.count) * 100).rounded())
            VStack(alignment: .leading, spacing: 12) {
                Text("\(right)/\(items.count)")
                    .font(.system(size: 64, weight: .bold))
                    .foregroundStyle(Theme.acc)
                Text(pct >= 80 ? "Great recall. You were really reading."
                     : pct >= 50 ? "Solid. A couple of details slipped past."
                     : "Worth a quick skim back before moving on.")
                HStack {
                    Button("Keep reading") { onDone("free", pct) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    Button("New questions") {
                        items = TextUtil.freeQuiz(ctx.text)
                        index = 0; right = 0; picked = nil; finished = false
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                }
            }
        } else {
            let it = items[index]
            VStack(alignment: .leading, spacing: 12) {
                Text("Question \(index + 1) of \(items.count)").font(.footnote).foregroundStyle(.secondary)
                Text(it.question).font(.system(.title3, design: .serif))
                ForEach(it.options.indices, id: \.self) { j in
                    Button {
                        guard picked == nil else { return }
                        picked = j
                        if j == it.answer { right += 1 }
                    } label: {
                        Text(it.options[j])
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderColor(j, it), lineWidth: 2))
                            .foregroundStyle(textColor(j, it))
                    }
                    .buttonStyle(.plain)
                }
                if let p = picked {
                    Text((p == it.answer ? "Correct. " : "Not quite. ") + it.why)
                        .foregroundStyle(.secondary)
                        .padding(14)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                    Button(index + 1 < items.count ? "Next" : "See score") {
                        if index + 1 < items.count { index += 1; picked = nil } else { finished = true }
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                }
            }
        }
    }

    private func borderColor(_ j: Int, _ it: TextUtil.QuizItem) -> Color {
        guard let p = picked else { return .clear }
        if j == it.answer { return Theme.okay }
        if j == p { return Theme.bad }
        return .clear
    }

    private func textColor(_ j: Int, _ it: TextUtil.QuizItem) -> Color {
        guard let p = picked else { return .primary }
        if j == it.answer { return Theme.okay }
        if j == p { return Theme.bad }
        return .primary
    }

    @ViewBuilder private var summaryView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("In 2 to 4 sentences: what happened, or what was the main idea?")
            TextEditor(text: $summary)
                .frame(minHeight: 150)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
            Button("Compare with key points") { keyPoints = TextUtil.keyPoints(ctx.text) }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(TextUtil.wordCount(summary) < 5)

            if !keyPoints.isEmpty {
                Text("Key points from the text").font(.headline).padding(.top, 8)
                ForEach(keyPoints, id: \.self) { k in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                        Text(k).font(.system(.body, design: .serif))
                    }
                }
                Text("How close was your summary?").padding(.top, 8)
                HStack {
                    Button("Got most of it") { onDone("summary", 100) }
                    Button("Got some") { onDone("summary", 60) }
                    Button("Missed a lot") { onDone("summary", 25) }
                }
                .buttonStyle(.bordered)
            }
        }
    }
}
