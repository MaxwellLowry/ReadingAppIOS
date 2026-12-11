import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Chapter summaries written by Apple's on-device model (Apple Intelligence), when the phone supports it.
enum AISummary {
    /// nil when the on-device model can be used; otherwise a short reason to show the reader.
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return nil
            case .unavailable(.deviceNotEligible):
                return "AI summaries need an iPhone that supports Apple Intelligence (iPhone 15 Pro or newer)."
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Turn on Apple Intelligence in Settings to get AI summaries."
            case .unavailable(.modelNotReady):
                return "Apple Intelligence is still downloading. Try again in a little while."
            default:
                return "AI summaries aren't available on this iPhone."
            }
        }
        return "AI summaries need iOS 26 or newer."
        #else
        return "AI summaries aren't available in this build."
        #endif
    }

    static var isAvailable: Bool { unavailableReason == nil }

    /// Summarizes text of any length by summarizing ~1,400-word pieces and then combining them.
    static func summarize(_ text: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let pieces = chunks(text, words: 1400)
            if pieces.count == 1 {
                return try await ask(
                    "Summarize this chapter in 4 to 6 sentences of plain language. Cover the main ideas, key events and people. Then add one line starting with \"Big idea:\" that states the single most important takeaway.\n\nCHAPTER:\n\(pieces[0])")
            }
            var notes: [String] = []
            for (i, p) in pieces.enumerated() {
                try Task.checkCancellation()
                let n = try await ask(
                    "This is part \(i + 1) of \(pieces.count) of a book chapter. In 2 to 3 sentences, summarize what happens or what is argued in this part.\n\nPART:\n\(p)")
                notes.append(n)
            }
            let joined = notes.enumerated().map { "Part \($0.offset + 1): \($0.element)" }.joined(separator: "\n")
            return try await ask(
                "Here are notes on each part of a book chapter, in order. Write one summary of the whole chapter in 4 to 6 sentences of plain language. Then add one line starting with \"Big idea:\" that states the single most important takeaway.\n\nNOTES:\n\(joined)")
        }
        #endif
        throw NSError(domain: "Readalong", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: unavailableReason ?? "AI summaries aren't available."])
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func ask(_ prompt: String) async throws -> String {
        let session = LanguageModelSession(
            instructions: "You help a reader check their understanding of a book. Be accurate, use only the text you are given, and write clearly for a college student.")
        let response = try await session.respond(to: prompt)
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    #endif

    private static func chunks(_ text: String, words limit: Int) -> [String] {
        var out: [String] = []
        var cur: [String] = []
        var n = 0
        for p in TextUtil.paragraphs(text) {
            let w = TextUtil.wordCount(p)
            if n + w > limit && !cur.isEmpty {
                out.append(cur.joined(separator: "\n\n"))
                cur = []
                n = 0
            }
            if w > limit {
                // A huge paragraph: split it by words.
                let ws = p.split(whereSeparator: { $0.isWhitespace })
                var i = 0
                while i < ws.count {
                    out.append(ws[i..<min(ws.count, i + limit)].joined(separator: " "))
                    i += limit
                }
                continue
            }
            cur.append(p)
            n += w
        }
        if !cur.isEmpty { out.append(cur.joined(separator: "\n\n")) }
        return out.isEmpty ? [text] : out
    }
}
