import Foundation

// MARK: - Content (bible.json, built by tools/graphi/build.py)

struct EraItem: Decodable, Sendable, Hashable {
    let lesson: String?
    let date: String?
    let text: String?
}

struct Era: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let number: Int
    let title: String
    let short: String?
    let dates: String
    let summary: String
    let items: [EraItem]

    var shortTitle: String { short ?? title }
}

struct Card: Decodable, Sendable, Hashable {
    let title: String
    let text: String
}

struct Question: Decodable, Sendable, Hashable, Identifiable {
    enum Kind: String, Decodable, Sendable { case choice, truefalse, order }
    let id: String
    let kind: Kind
    let prompt: String
    let answers: [String]?
    let truth: Bool?
    let items: [String]?
}

struct Lesson: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let era: String
    let title: String
    let ref: String
    let date: String
    let books: [String]
    let kind: String
    let cards: [Card]
    let retenir: String
    let detail: [String]
    let questions: [Question]

    /// A lesson that presents books rather than one story (Job, Psaumes, « Les livres d'histoire »…).
    var isAboutBooks: Bool { kind == "livres" }
}

struct Verse: Decodable, Sendable, Hashable {
    let text: String
    let ref: String
}

struct Book: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let group: String
    let chapters: String
    let era: String
    let greek: Bool
    let phrase: String
    let summary: String
    let when: String
    let author: String
    let stories: [String]
    let verse: Verse
    let church: String?

    var testament: String { Library.shared.group(group)?.testament ?? "AT" }
}

struct BookGroup: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let testament: String
    let title: String
}

private struct Bible: Decodable {
    let eras: [Era]
    let lessons: [Lesson]
    let books: [Book]
    let groups: [BookGroup]
}

// MARK: - Library

/// Everything the app teaches, loaded once. Lessons are in the order of the path (the order of time).
final class Library: Sendable {
    static let shared = Library()

    let eras: [Era]
    let lessons: [Lesson]
    let books: [Book]
    let groups: [BookGroup]
    private let lessonIndex: [String: Int]
    private let eraIndex: [String: Int]
    private let bookIndex: [String: Int]
    private let questionIndex: [String: QuestionRef]

    struct QuestionRef: Sendable {
        let lesson: Int
        let question: Int
    }

    private init() {
        var bible = Bible(eras: [], lessons: [], books: [], groups: [])
        if let url = Bundle.main.url(forResource: "bible", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(Bible.self, from: data) {
            bible = decoded
        }
        eras = bible.eras
        lessons = bible.lessons
        books = bible.books
        groups = bible.groups
        lessonIndex = Dictionary(uniqueKeysWithValues: bible.lessons.enumerated().map { ($1.id, $0) })
        eraIndex = Dictionary(uniqueKeysWithValues: bible.eras.enumerated().map { ($1.id, $0) })
        bookIndex = Dictionary(uniqueKeysWithValues: bible.books.enumerated().map { ($1.id, $0) })
        var questions: [String: QuestionRef] = [:]
        for (l, lesson) in bible.lessons.enumerated() {
            for (q, question) in lesson.questions.enumerated() {
                questions[question.id] = QuestionRef(lesson: l, question: q)
            }
        }
        questionIndex = questions
    }

    func lesson(_ id: String) -> Lesson? { lessonIndex[id].map { lessons[$0] } }
    func era(_ id: String) -> Era? { eraIndex[id].map { eras[$0] } }
    func book(_ id: String) -> Book? { bookIndex[id].map { books[$0] } }
    func group(_ id: String) -> BookGroup? { groups.first { $0.id == id } }

    /// Position in the path, which is also the order of time.
    func position(_ lessonID: String) -> Int { lessonIndex[lessonID] ?? 0 }
    func eraPosition(_ eraID: String) -> Int { eraIndex[eraID] ?? 0 }

    func lessons(in eraID: String) -> [Lesson] { lessons.filter { $0.era == eraID } }
    var erasWithLessons: [Era] { eras.filter { era in lessons.contains { $0.era == era.id } } }

    func previous(_ lesson: Lesson) -> Lesson? {
        let i = position(lesson.id)
        return i > 0 ? lessons[i - 1] : nil
    }

    func next(_ lesson: Lesson) -> Lesson? {
        let i = position(lesson.id)
        return i + 1 < lessons.count ? lessons[i + 1] : nil
    }

    func books(inGroup id: String) -> [Book] { books.filter { $0.group == id } }
    func lessons(forBook id: String) -> [Lesson] { lessons.filter { $0.books.contains(id) } }

    func question(_ id: String) -> (lesson: Lesson, question: Question)? {
        guard let ref = questionIndex[id] else { return nil }
        let lesson = lessons[ref.lesson]
        return (lesson, lesson.questions[ref.question])
    }
}
