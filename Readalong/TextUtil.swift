import Foundation

enum TextUtil {
    struct QuizItem: Identifiable {
        let id = UUID()
        let question: String
        let options: [String]
        let answer: Int
        let why: String
    }

    static func paragraphs(_ t: String) -> [String] {
        t.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func wordCount(_ s: String) -> Int {
        s.split(whereSeparator: { $0.isWhitespace }).count
    }

    private static func full(_ s: String) -> NSRange {
        NSRange(location: 0, length: (s as NSString).length)
    }

    private static let splitRE = try! NSRegularExpression(
        pattern: #"([.!?…]+["'”’)\]]*)\s+(?=["'“‘(\[]?[A-Z0-9])"#)
    private static let abbrRE = try! NSRegularExpression(
        pattern: #"\b(Mr|Mrs|Ms|Dr|Prof|St|Jr|Sr|vs|Fig|No|Vol|Ch|Eq|e\.g|i\.e|etc|U\.S)\.$"#,
        options: [.caseInsensitive])
    private static let wordRE = try! NSRegularExpression(pattern: #"\b[A-Za-z][A-Za-z'’-]*[A-Za-z]\b"#)

    static func sentences(_ p: String) -> [String] {
        let marked = splitRE.stringByReplacingMatches(in: p, range: full(p), withTemplate: "$1\u{1}")
        var out: [String] = []
        for part in marked.components(separatedBy: "\u{1}") {
            let t = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { continue }
            if let last = out.last, abbrRE.firstMatch(in: last, range: full(last)) != nil {
                out[out.count - 1] = last + " " + t
            } else {
                out.append(t)
            }
        }
        return out
    }

    /// Words with their UTF-16 offset in the string.
    static func words(in s: String) -> [(String, Int)] {
        let ns = s as NSString
        return wordRE.matches(in: s, range: full(s)).map { (ns.substring(with: $0.range), $0.range.location) }
    }

    static let stop: Set<String> = Set("""
    a an the and or but if of to in on at by for with from as is was were be been being are it its this that these those he she they we you i his her hers their theirs our your my me him them us not no nor so than then there here what which who whom whose when where why how all any each few more most other some such only own same too very can will just should would could may might must shall do does did done have has had into about over after before again further once up down out off under between through during without within upon also said one two three onto much many like well even still back away while because although though since until unless whether either neither every another something nothing anything everything someone anyone everyone
    """.split(whereSeparator: { $0.isWhitespace }).map(String.init))

    static func freeQuiz(_ text: String, count n: Int = 5) -> [QuizItem] {
        let ok = paragraphs(text).flatMap { sentences($0) }.filter {
            let w = wordCount($0)
            return w >= 8 && w <= 40
        }
        guard !ok.isEmpty else { return [] }

        let toks = words(in: text).map { $0.0 }
        var freq: [String: Int] = [:]
        for t in toks { freq[t.lowercased(), default: 0] += 1 }
        var seen = Set<String>()
        var pool: [String] = []
        for t in toks where t.count >= 4 && !stop.contains(t.lowercased()) {
            if seen.insert(t).inserted { pool.append(t) }
        }

        func suffix(_ w: String) -> String {
            let l = w.lowercased()
            for s in ["tion", "ing", "ed", "ly", "s"] where l.hasSuffix(s) { return s }
            return ""
        }

        func make(_ s: String) -> QuizItem? {
            let ws = words(in: s).filter { $0.1 > 0 && $0.0.count >= 5 && !stop.contains($0.0.lowercased()) }
            guard !ws.isEmpty else { return nil }
            let scored: [((String, Int), Double)] = ws.map { w in
                let f = freq[w.0.lowercased()] ?? 0
                var v = Double(w.0.count)
                if w.0.first?.isUppercase == true { v += 5 }
                if f >= 2 && f <= 12 { v += 2 }
                if f > 25 { v -= 6 }
                return (w, v + Double.random(in: 0..<2))
            }
            guard let best = scored.max(by: { $0.1 < $1.1 })?.0 else { return nil }
            let ans = best.0
            let cap = ans.first?.isUppercase == true
            let low = s.lowercased()

            var cands = pool.filter {
                $0.lowercased() != ans.lowercased() && !low.contains($0.lowercased()) && ($0.first?.isUppercase == true) == cap
            }
            let near = cands.filter { abs($0.count - ans.count) <= 3 }
            if near.count >= 3 { cands = near }
            let sa = suffix(ans)
            let ordered = cands.filter { suffix($0) == sa }.shuffled() + cands.filter { suffix($0) != sa }.shuffled()

            var ds: [String] = []
            var dseen = Set<String>()
            for t in ordered {
                let v = cap ? t : t.lowercased()
                if v.lowercased() != ans.lowercased() && dseen.insert(v.lowercased()).inserted { ds.append(v) }
                if ds.count == 3 { break }
            }
            guard ds.count == 3 else { return nil }

            let opts = ([ans] + ds).shuffled()
            let q = (s as NSString).replacingCharacters(in: NSRange(location: best.1, length: (ans as NSString).length),
                                                       with: "_____")
            return QuizItem(question: "Fill in the blank: “\(q)”", options: opts,
                            answer: opts.firstIndex(of: ans) ?? 0, why: "From the text: “\(s)”")
        }

        var items: [QuizItem] = []
        var tried = Set<Int>()
        let step = Double(ok.count) / Double(n)
        for k in 0..<n {
            for _ in 0..<6 {
                let idx = min(ok.count - 1, Int(Double(k) * step + Double.random(in: 0..<max(1, step))))
                if tried.contains(idx) { continue }
                tried.insert(idx)
                if let it = make(ok[idx]) { items.append(it); break }
            }
        }
        for idx in Array(ok.indices).shuffled() {
            if items.count >= n { break }
            if tried.contains(idx) { continue }
            tried.insert(idx)
            if let it = make(ok[idx]) { items.append(it) }
        }
        return items
    }

    static func keyPoints(_ text: String, k: Int = 4) -> [String] {
        let all = paragraphs(text).flatMap { sentences($0) }
        var f: [String: Int] = [:]
        for w in words(in: text).map({ $0.0.lowercased() }) where !stop.contains(w) { f[w, default: 0] += 1 }
        var scored: [(Int, String, Double)] = []
        for (i, s) in all.enumerated() {
            let wc = wordCount(s)
            guard wc >= 6 && wc <= 45 else { continue }
            let ws = words(in: s).map { $0.0.lowercased() }
            var v = 0.0
            for w in ws where !stop.contains(w) { v += log(1 + Double(f[w] ?? 0)) }
            v = v / Double(max(1, ws.count)).squareRoot() + (i < 2 ? 0.4 : 0)
            scored.append((i, s, v))
        }
        return scored.sorted { $0.2 > $1.2 }.prefix(k).sorted { $0.0 < $1.0 }.map { $0.1 }
    }
}
