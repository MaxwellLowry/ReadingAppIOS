import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xff) / 255,
                  green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255,
                  alpha: 1)
    }

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        }
    }
}

enum Theme {
    static let fieldUI = UIColor.dynamic(0x2b2d7c, 0x1d1e55)
    static let accUI = UIColor.dynamic(0xf2522f, 0xff7a5c)
    static let hlUI = UIColor.dynamic(0xffe3da, 0x4a2a22)
    static let cardUI = UIColor.dynamic(0xf3f3f9, 0x1b1b30)

    static let field = Color(fieldUI)
    static let acc = Color(accUI)
    static let hl = Color(hlUI)
    static let card = Color(cardUI)
    static let okay = Color(UIColor.dynamic(0x1f7a4d, 0x5fd39a))
    static let bad = Color(UIColor.dynamic(0xc2311b, 0xff8a73))
}

enum Streak {
    private static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    private static var yesterday: String {
        key(Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date())
    }

    static func touch() {
        let d = UserDefaults.standard
        let today = key(Date())
        let last = d.string(forKey: "streakLast") ?? ""
        if last == today { return }
        let n = last == yesterday ? d.integer(forKey: "streakN") + 1 : 1
        d.set(n, forKey: "streakN")
        d.set(today, forKey: "streakLast")
    }

    static var current: Int {
        let d = UserDefaults.standard
        let last = d.string(forKey: "streakLast") ?? ""
        return (last == key(Date()) || last == yesterday) ? d.integer(forKey: "streakN") : 0
    }
}
