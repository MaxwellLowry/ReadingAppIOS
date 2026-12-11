import Foundation
import SwiftUI

struct BookSection: Codable, Hashable {
    var title: String
    var text: String
}

struct Book: Codable, Identifiable {
    let id: String
    var title: String
    var sections: [BookSection]
}

struct QuizResult: Codable, Hashable {
    var date: Date
    var kind: String
    var pct: Int
}

struct BookProgress: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    var sectionCount: Int
    var section: Int = 0
    var sentence: Int = 0
    var done: [Int] = []
    var since: [Int] = []
    var quizzes: [QuizResult] = []
    var fraction: Double = 0
    var updated: Date = Date()
}

final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var rate: Double { didSet { d.set(rate, forKey: "rate") } }
    @Published var fontSize: Double { didSet { d.set(fontSize, forKey: "fontSize") } }
    @Published var voiceID: String { didSet { d.set(voiceID, forKey: "voiceID") } }
    @Published var quizEvery: Int { didSet { d.set(quizEvery, forKey: "quizEvery") } }
    /// "kokoro" (natural, on-device AI voices) or "apple" (iPhone voices)
    @Published var engine: String { didSet { d.set(engine, forKey: "engine") } }
    @Published var kokoroVoice: String { didSet { d.set(kokoroVoice, forKey: "kokoroVoice") } }

    private init() {
        let d = UserDefaults.standard
        engine = d.string(forKey: "engine") ?? "apple"
        kokoroVoice = d.string(forKey: "kokoroVoice") ?? "af_heart"
        rate = d.object(forKey: "rate") as? Double ?? 1.0
        fontSize = d.object(forKey: "fontSize") as? Double ?? 20
        voiceID = d.string(forKey: "voiceID") ?? ""
        quizEvery = d.object(forKey: "quizEvery") as? Int ?? 1
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var progress: [BookProgress] = []
    @Published var showSample: Bool

    private let dir: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("Readalong", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("books", isDirectory: true),
                                                 withIntermediateDirectories: true)
        showSample = !UserDefaults.standard.bool(forKey: "sampleRemoved")
        if let data = try? Data(contentsOf: progressURL),
           let list = try? JSONDecoder().decode([BookProgress].self, from: data) {
            progress = list
        }
    }

    private var progressURL: URL { dir.appendingPathComponent("progress.json") }
    private func bookURL(_ id: String) -> URL { dir.appendingPathComponent("books/\(id).json") }

    var libraryItems: [BookProgress] {
        var list = progress.sorted { $0.updated > $1.updated }
        if showSample && !list.contains(where: { $0.id == SampleBook.book.id }) {
            let b = SampleBook.book
            list.append(BookProgress(id: b.id, title: b.title, sectionCount: b.sections.count))
        }
        return list
    }

    var chaptersFinished: Int { progress.reduce(0) { $0 + $1.done.count } }

    var averageScore: Int? {
        let q = progress.flatMap { $0.quizzes }
        guard !q.isEmpty else { return nil }
        return q.reduce(0) { $0 + $1.pct } / q.count
    }

    func book(_ id: String) -> Book? {
        if id == SampleBook.book.id { return SampleBook.book }
        guard let data = try? Data(contentsOf: bookURL(id)) else { return nil }
        return try? JSONDecoder().decode(Book.self, from: data)
    }

    func add(_ b: Book) {
        if let data = try? JSONEncoder().encode(b) {
            try? data.write(to: bookURL(b.id), options: .atomic)
        }
        progress.removeAll { $0.id == b.id }
        progress.append(BookProgress(id: b.id, title: b.title, sectionCount: b.sections.count))
        saveProgress()
    }

    func progressFor(_ b: Book) -> BookProgress {
        progress.first { $0.id == b.id } ?? BookProgress(id: b.id, title: b.title, sectionCount: b.sections.count)
    }

    func update(_ p: BookProgress) {
        var p = p
        p.updated = Date()
        if let i = progress.firstIndex(where: { $0.id == p.id }) {
            progress[i] = p
        } else {
            progress.append(p)
        }
        saveProgress()
    }

    func remove(_ id: String) {
        if id == SampleBook.book.id {
            UserDefaults.standard.set(true, forKey: "sampleRemoved")
            showSample = false
        } else {
            try? FileManager.default.removeItem(at: bookURL(id))
        }
        progress.removeAll { $0.id == id }
        saveProgress()
    }

    private func saveProgress() {
        if let data = try? JSONEncoder().encode(progress) {
            try? data.write(to: progressURL, options: .atomic)
        }
    }
}

enum SampleBook {
    static let book = Book(id: "sample", title: "How a rocket engine works", sections: [
        BookSection(title: "1. Fire in a can", text: """
A liquid rocket engine is, at its heart, a very controlled fire. Two liquids are stored in separate tanks: a fuel, such as kerosene or methane, and an oxidizer, usually liquid oxygen. Neither one burns on its own. When they meet inside the combustion chamber, they react violently and release an enormous amount of heat.

That heat turns the propellants into hot gas at very high pressure. The gas has only one way out, which is through the nozzle at the back of the engine. Throwing that gas backward pushes the rocket forward. This is Newton's third law at work, and it is why a rocket can fly in the vacuum of space, where there is no air to push against.
"""),
        BookSection(title: "2. Getting the propellants in", text: """
Feeding the chamber is harder than it sounds. The chamber pressure can be many times higher than the pressure in the tanks, so the propellants have to be forced in. Small engines often use pressurized helium to squeeze the tanks. Larger engines use turbopumps, which are spinning pumps driven by a small turbine.

The turbine needs its own hot gas to spin. In a gas generator cycle, a small amount of propellant is burned in a separate chamber just to drive the turbine, and that exhaust is thrown overboard. In a staged combustion cycle, the turbine exhaust is sent into the main chamber instead, which wastes less propellant but makes the engine far more complex.

The injector sits at the top of the chamber. It sprays fuel and oxidizer through hundreds of small holes so they mix quickly and burn evenly.
"""),
        BookSection(title: "3. Keeping it from melting", text: """
The gas inside the chamber can be hotter than the melting point of almost any metal. Engineers keep the walls alive with cooling. In regenerative cooling, cold fuel flows through channels in the chamber wall before it is injected, soaking up heat like a radiator. In film cooling, a thin layer of fuel is sprayed along the inside of the wall, so the hottest gas never touches the metal directly.

The nozzle has a special shape. It narrows to a throat and then widens again into a bell. At the throat the gas reaches the speed of sound, and in the widening bell it keeps speeding up, turning heat into motion. A well designed nozzle is the reason a small engine can produce a surprising amount of thrust.
""")
    ])
}
