import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: Store
    @State private var importing = false
    @State private var busy: (Int, Int)?
    @State private var errorText: String?
    @State private var openID: String?
    @State private var confirmDelete: BookProgress?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    hero
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Your books").font(.system(size: 28, weight: .bold))
                        let items = store.libraryItems
                        if items.isEmpty {
                            Text("No books yet. Import a PDF to start.").foregroundStyle(.secondary)
                        }
                        ForEach(items) { p in card(p) }
                    }
                    .padding(20)
                }
            }
            .background(Color(UIColor.systemBackground))
            .navigationDestination(item: $openID) { id in ReaderView(bookID: id) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
                switch result {
                case .success(let url): importPDF(url)
                case .failure(let e): errorText = e.localizedDescription
                }
            }
            .confirmationDialog("Remove this book?", isPresented: Binding(
                get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                titleVisibility: .visible, presenting: confirmDelete) { p in
                Button("Remove \(p.title)", role: .destructive) { store.remove(p.id) }
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Readalong").font(.system(size: 46, weight: .bold))
            Text("Import a PDF. Listen while every word lights up, or read at your own pace, then take a quick quiz after each chapter.")
                .font(.body)
                .opacity(0.92)

            Button { importing = true } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Import a PDF").font(.title3.weight(.bold))
                    Text("Text PDFs work best").font(.footnote).opacity(0.9)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, 14)
                .background(Theme.acc, in: RoundedRectangle(cornerRadius: 18))
            }
            .disabled(busy != nil)

            if let b = busy {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: Double(b.0), total: Double(max(1, b.1))).tint(.white)
                    Text(b.1 > 1 ? "Reading page \(b.0) of \(b.1)" : "Opening…").font(.footnote)
                }
            }
            if let e = errorText {
                Text(e)
                    .font(.footnote)
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(Color(UIColor(hex: 0xa3260e)))
            }

            HStack(alignment: .top, spacing: 28) {
                stat("\(Streak.current)", "day streak")
                stat("\(store.chaptersFinished)", "chapters done")
                stat(store.averageScore.map { "\($0)%" } ?? "–", "avg quiz")
            }
            .padding(.top, 10)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.field.ignoresSafeArea(edges: .top))
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 34, weight: .bold)).foregroundStyle(Color(UIColor(hex: 0xffb8a6)))
            Text(label).font(.footnote).opacity(0.85)
        }
    }

    private func card(_ p: BookProgress) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Text(p.title).font(.title3.weight(.semibold)).lineLimit(3)
                Spacer()
                Menu {
                    Button("Remove", role: .destructive) { confirmDelete = p }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 36, height: 36)
                }
                .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                if p.id == SampleBook.book.id {
                    Text("Sample book").font(.caption)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .overlay(Capsule().stroke(Color.secondary.opacity(0.4)))
                }
                Text("Chapter \(min(p.section + 1, p.sectionCount)) of \(p.sectionCount)"
                     + (p.quizzes.isEmpty ? "" : " · \(p.quizzes.count) quiz\(p.quizzes.count > 1 ? "zes" : "")"))
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            ProgressView(value: min(1, p.fraction)).tint(Theme.acc)
            Button(p.fraction > 0 ? "Continue" : "Start reading") { openID = p.id }
                .buttonStyle(.borderedProminent)
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private func importPDF(_ url: URL) {
        errorText = nil
        busy = (0, 1)
        Task {
            do {
                let book = try await PDFImporter.load(url: url) { i, n in
                    Task { @MainActor in busy = (i, n) }
                }
                store.add(book)
                busy = nil
                openID = book.id
            } catch {
                busy = nil
                errorText = error.localizedDescription
            }
        }
    }
}
