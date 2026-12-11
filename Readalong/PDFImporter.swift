import Foundation
import PDFKit

enum ImportError: LocalizedError {
    case unreadable
    case noText

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "Couldn't open that PDF."
        case .noText:
            return "This PDF looks like scanned images, so there is no text to read aloud. Try a PDF where you can select the words."
        }
    }
}

enum PDFImporter {
    struct PageText {
        var text: String
        var head: String
    }

    static func load(url: URL, onPage: @escaping @Sendable (Int, Int) -> Void) async throws -> Book {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let name = url.deletingPathExtension().lastPathComponent
        return try await Task.detached(priority: .userInitiated) {
            try build(data: data, fallbackName: name, onPage: onPage)
        }.value
    }

    static func build(data: Data, fallbackName: String, onPage: (Int, Int) -> Void) throws -> Book {
        guard let doc = PDFDocument(data: data) else { throw ImportError.unreadable }
        let n = doc.pageCount
        var pages: [PageText] = []
        for i in 0..<n {
            autoreleasepool {
                pages.append(pageText(doc.page(at: i)?.string ?? ""))
            }
            onPage(i + 1, n)
        }
        let total = pages.reduce(0) { $0 + $1.text.count }
        if total < 300 { throw ImportError.noText }

        let secs = sections(pages: pages, marks: outlineMarks(doc))
        if secs.isEmpty { throw ImportError.noText }

        var title = fallbackName.replacingOccurrences(of: "_", with: " ")
        if let t = doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String {
            let tt = t.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = tt.lowercased()
            if !tt.isEmpty && tt.count < 120 && !lower.hasPrefix("untitled") && !lower.hasPrefix("microsoft word") {
                title = tt
            }
        }
        return Book(id: UUID().uuidString, title: title, sections: secs)
    }

    // MARK: - Page text

    private static let pageNumRE = try! NSRegularExpression(
        pattern: #"^(\d{1,4}|[ivxlc]{1,6}|page \d+( of \d+)?)$"#, options: [.caseInsensitive])
    private static let headingRE = try! NSRegularExpression(
        pattern: #"^(chapter|part|book|section)\s+([0-9]+|[ivxlc]+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|\w+teen|twenty[\w-]*)\b.*$"#,
        options: [.caseInsensitive, .anchorsMatchLines])

    private static func full(_ s: String) -> NSRange { NSRange(location: 0, length: (s as NSString).length) }

    static func pageText(_ raw: String) -> PageText {
        let lines = raw.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && pageNumRE.firstMatch(in: $0, range: full($0)) == nil }
        guard !lines.isEmpty else { return PageText(text: "", head: "") }

        let lens = lines.map { $0.count }.sorted()
        let fullLen = Double(lens[Int(Double(lens.count - 1) * 0.85)])
        var out = ""
        for (i, l) in lines.enumerated() {
            let next = i + 1 < lines.count ? lines[i + 1] : nil
            if l.count > 1, l.hasSuffix("-"), let nx = next, let f = nx.first, f.isLowercase,
               let pen = l.dropLast().last, pen.isLowercase {
                out += String(l.dropLast())
                continue
            }
            let endsSentence = l.last.map { ".!?:\"”’)".contains($0) } ?? false
            let para = endsSentence && Double(l.count) < fullLen * 0.8
            out += l + (para ? "\n\n" : " ")
        }
        return PageText(text: out.trimmingCharacters(in: .whitespacesAndNewlines),
                        head: lines.prefix(3).joined(separator: "\n"))
    }

    // MARK: - Chapters

    static func outlineMarks(_ doc: PDFDocument) -> [(Int, String)] {
        guard let root = doc.outlineRoot, root.numberOfChildren > 0 else { return [] }
        var items: [PDFOutline] = (0..<root.numberOfChildren).compactMap { root.child(at: $0) }
        if items.count <= 3 {
            let kids = items.flatMap { o in (0..<o.numberOfChildren).compactMap { o.child(at: $0) } }
            if kids.count > items.count { items = kids }
        }
        var out: [(Int, String)] = []
        for o in items {
            let page = o.destination?.page ?? (o.action as? PDFActionGoTo)?.destination.page
            guard let p = page else { continue }
            let idx = doc.index(for: p)
            if idx >= 0 && idx < doc.pageCount {
                out.append((idx, (o.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)))
            }
        }
        out.sort { $0.0 < $1.0 }
        var dedup: [(Int, String)] = []
        for m in out where dedup.last?.0 != m.0 { dedup.append(m) }
        return dedup
    }

    static func joinPages(_ ps: ArraySlice<PageText>) -> String {
        var a = ""
        for p in ps where !p.text.isEmpty {
            if a.isEmpty {
                a = p.text
            } else if let l = a.last, ".!?\"”’)".contains(l) {
                a += "\n\n" + p.text
            } else {
                a += " " + p.text
            }
        }
        return a
    }

    static func chunk(_ text: String, target: Int = 2200, label: String = "Part") -> [BookSection] {
        var out: [String] = []
        var cur: [String] = []
        var n = 0
        for p in TextUtil.paragraphs(text) {
            cur.append(p)
            n += TextUtil.wordCount(p)
            if n >= target {
                out.append(cur.joined(separator: "\n\n"))
                cur = []
                n = 0
            }
        }
        if !cur.isEmpty {
            if !out.isEmpty && Double(n) < Double(target) * 0.35 {
                out[out.count - 1] += "\n\n" + cur.joined(separator: "\n\n")
            } else {
                out.append(cur.joined(separator: "\n\n"))
            }
        }
        return out.enumerated().map { pair in
            BookSection(title: "\(label) \(pair.offset + 1)", text: pair.element)
        }
    }

    static func sections(pages: [PageText], marks: [(Int, String)]) -> [BookSection] {
        func byMarks(_ m: [(Int, String)]) -> [BookSection] {
            var ms = m
            if let f = ms.first, f.0 > 0 { ms.insert((0, "Opening pages"), at: 0) }
            var out: [BookSection] = []
            for i in ms.indices {
                let start = ms[i].0
                let end = max(start, i + 1 < ms.count ? ms[i + 1].0 : pages.count)
                let title = ms[i].1.isEmpty ? "Section \(i + 1)" : ms[i].1
                out.append(BookSection(title: title, text: joinPages(pages[start..<min(end, pages.count)])))
            }
            return out
        }

        var secs: [BookSection]
        if marks.count >= 2 {
            secs = byMarks(marks)
        } else {
            var hits: [(Int, String)] = []
            for (i, p) in pages.enumerated() {
                if let m = headingRE.firstMatch(in: p.head, range: full(p.head)) {
                    hits.append((i, String((p.head as NSString).substring(with: m.range).prefix(70))))
                }
            }
            secs = hits.count >= 2 ? byMarks(hits) : chunk(joinPages(pages[...]))
        }

        var out: [BookSection] = []
        for s in secs {
            var s = s
            if s.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            if let prev = out.last, TextUtil.wordCount(prev.text) < 150 {
                out.removeLast()
                s.text = prev.text + "\n\n" + s.text
            }
            out.append(s)
        }
        return out.flatMap { s in
            TextUtil.wordCount(s.text) > 9000 ? chunk(s.text, target: 4000, label: s.title + " ·") : [s]
        }
    }
}
