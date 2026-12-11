import SwiftUI
import UIKit

/// A read-only text view that highlights the current sentence and spoken word,
/// dims the rest while playing, follows along by scrolling, and reports taps by sentence.
struct ReaderTextView: UIViewRepresentable {
    let contentID: String
    let title: String
    let paragraphs: [[String]]
    let current: Int
    let word: NSRange?
    let dim: Bool
    let fontSize: CGFloat
    var onTap: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView(usingTextLayoutManager: false)
        tv.isEditable = false
        tv.isSelectable = false
        tv.backgroundColor = .clear
        tv.textContainerInset = UIEdgeInsets(top: 20, left: 20, bottom: 220, right: 20)
        tv.alwaysBounceVertical = true
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tv.addGestureRecognizer(tap)
        context.coordinator.tv = tv
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        let c = context.coordinator
        c.onTap = onTap
        if c.contentID != contentID || c.fontSize != fontSize {
            let fresh = c.contentID != contentID
            c.contentID = contentID
            c.fontSize = fontSize
            c.build(title: title, paragraphs: paragraphs, size: fontSize)
            c.apply(current: current, word: word, dim: dim, force: true)
            DispatchQueue.main.async { c.scroll(to: current, animated: false, onlyIfNeeded: !fresh) }
        } else {
            c.apply(current: current, word: word, dim: dim, force: false)
        }
    }

    final class Coordinator: NSObject {
        weak var tv: UITextView?
        var onTap: ((Int) -> Void)?
        var contentID = ""
        var fontSize: CGFloat = 0
        private var ranges: [NSRange] = []
        private var bodyStart = 0
        private var lastCurrent = -1
        private var lastWord: NSRange?
        private var lastDim = false

        private var dimColor: UIColor { UIColor.label.withAlphaComponent(0.38) }

        func build(title: String, paragraphs: [[String]], size: CGFloat) {
            guard let tv else { return }
            let serif = UIFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif)
            let body = serif.map { UIFont(descriptor: $0, size: size) } ?? UIFont.systemFont(ofSize: size)
            let titleFont = UIFont.systemFont(ofSize: size * 1.7, weight: .bold)

            let para = NSMutableParagraphStyle()
            para.lineSpacing = size * 0.42
            para.paragraphSpacing = size * 0.9
            let tpara = NSMutableParagraphStyle()
            tpara.paragraphSpacing = size * 1.1

            let base: [NSAttributedString.Key: Any] = [.font: body, .foregroundColor: UIColor.label, .paragraphStyle: para]
            let s = NSMutableAttributedString(string: title + "\n",
                                              attributes: [.font: titleFont, .foregroundColor: UIColor.label, .paragraphStyle: tpara])
            bodyStart = s.length
            ranges = []
            for (pi, p) in paragraphs.enumerated() {
                for (si, sent) in p.enumerated() {
                    let start = s.length
                    s.append(NSAttributedString(string: sent, attributes: base))
                    ranges.append(NSRange(location: start, length: (sent as NSString).length))
                    if si < p.count - 1 { s.append(NSAttributedString(string: " ", attributes: base)) }
                }
                if pi < paragraphs.count - 1 { s.append(NSAttributedString(string: "\n", attributes: base)) }
            }
            tv.attributedText = s
            lastCurrent = -1
            lastWord = nil
            lastDim = false
        }

        func apply(current: Int, word: NSRange?, dim: Bool, force: Bool) {
            guard let tv else { return }
            if !force && current == lastCurrent && word == lastWord && dim == lastDim { return }
            let ts = tv.textStorage
            ts.beginEditing()
            if dim != lastDim || force {
                let all = NSRange(location: bodyStart, length: max(0, ts.length - bodyStart))
                ts.removeAttribute(.backgroundColor, range: all)
                ts.addAttribute(.foregroundColor, value: dim ? dimColor : UIColor.label, range: all)
            } else if lastCurrent >= 0 && lastCurrent < ranges.count {
                let r = ranges[lastCurrent]
                ts.removeAttribute(.backgroundColor, range: r)
                ts.addAttribute(.foregroundColor, value: dim ? dimColor : UIColor.label, range: r)
            }
            if current >= 0 && current < ranges.count {
                let r = ranges[current]
                ts.addAttribute(.backgroundColor, value: Theme.hlUI, range: r)
                ts.addAttribute(.foregroundColor, value: UIColor.label, range: r)
                if let w = word, w.location >= 0, w.location + w.length <= r.length {
                    let wr = NSRange(location: r.location + w.location, length: w.length)
                    ts.addAttribute(.backgroundColor, value: Theme.accUI, range: wr)
                    ts.addAttribute(.foregroundColor, value: UIColor.white, range: wr)
                }
            }
            ts.endEditing()
            let moved = current != lastCurrent
            lastCurrent = current
            lastWord = word
            lastDim = dim
            if moved && !force { scroll(to: current, animated: true, onlyIfNeeded: true) }
        }

        func scroll(to i: Int, animated: Bool, onlyIfNeeded: Bool) {
            guard let tv, i >= 0, i < ranges.count, tv.bounds.height > 0 else { return }
            let lm = tv.layoutManager
            lm.ensureLayout(for: tv.textContainer)
            let glyphs = lm.glyphRange(forCharacterRange: ranges[i], actualCharacterRange: nil)
            var rect = lm.boundingRect(forGlyphRange: glyphs, in: tv.textContainer)
            rect.origin.y += tv.textContainerInset.top
            let h = tv.bounds.height
            let top = tv.contentOffset.y
            if onlyIfNeeded && rect.minY > top + 60 && rect.maxY < top + h * 0.62 { return }
            let maxY = max(0, tv.contentSize.height - h + tv.adjustedContentInset.bottom)
            let y = min(max(-tv.adjustedContentInset.top, rect.minY - h * 0.3), maxY)
            tv.setContentOffset(CGPoint(x: 0, y: y), animated: animated)
        }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let tv else { return }
            var p = g.location(in: tv)
            p.x -= tv.textContainerInset.left
            p.y -= tv.textContainerInset.top
            let idx = tv.layoutManager.characterIndex(for: p, in: tv.textContainer,
                                                      fractionOfDistanceBetweenInsertionPoints: nil)
            if let i = ranges.firstIndex(where: { idx >= $0.location && idx <= $0.location + $0.length }) {
                onTap?(i)
            }
        }
    }
}
