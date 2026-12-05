import Foundation
import Observation

/// One question as it is asked: answers already shuffled.
struct QuizItem: Identifiable, Sendable, Hashable {
    enum Kind: Sendable, Hashable {
        case choice(options: [String], correct: Int)
        /// `items` in the right order, `shuffled` as shown.
        case order(items: [String], shuffled: [String])
    }

    let id: String
    let prompt: String
    let kind: Kind
    /// The lesson it comes from, to show « À retenir » after the answer.
    let lessonID: String?
    /// A question of a lesson, which has a place in the spaced review.
    let reviewable: Bool
    /// Counts for the score (reminders at the start of a lesson do not).
    let counts: Bool

    var correctText: String {
        switch kind {
        case .choice(let options, let correct): options[correct]
        case .order(let items, _): items.joined(separator: " → ")
        }
    }

    var isChoice: Bool {
        if case .choice = kind { return true }
        return false
    }
}

enum Scope: Hashable {
    case learned
    case era(String)
    case everything
}

/// Builds the questions of each kind of session.
@MainActor
enum QuizBuilder {
    private static var library: Library { .shared }

    static func item(_ q: Question, lesson: Lesson, reviewable: Bool, counts: Bool = true) -> QuizItem {
        switch q.kind {
        case .choice:
            let answers = q.answers ?? []
            let options = answers.shuffled()
            return QuizItem(id: q.id, prompt: q.prompt,
                            kind: .choice(options: options, correct: options.firstIndex(of: answers.first ?? "") ?? 0),
                            lessonID: lesson.id, reviewable: reviewable, counts: counts)
        case .truefalse:
            return QuizItem(id: q.id, prompt: q.prompt,
                            kind: .choice(options: ["Vrai", "Faux"], correct: q.truth == true ? 0 : 1),
                            lessonID: lesson.id, reviewable: reviewable, counts: counts)
        case .order:
            let items = q.items ?? []
            var shuffled = items.shuffled()
            if shuffled == items, items.count > 1 { shuffled.swapAt(0, items.count - 1) }
            return QuizItem(id: q.id, prompt: q.prompt, kind: .order(items: items, shuffled: shuffled),
                            lessonID: lesson.id, reviewable: reviewable, counts: counts)
        }
    }

    /// Two reminders from earlier lessons, then all the questions of the lesson, and one « which came first? »
    /// with an earlier era.
    static func lesson(_ lesson: Lesson, store: Store) -> [QuizItem] {
        let reminders = store.dueReviews(limit: 2).compactMap { id -> QuizItem? in
            guard let found = library.question(id), found.lesson.id != lesson.id else { return nil }
            return item(found.question, lesson: found.lesson, reviewable: true, counts: false)
        }
        var own = lesson.questions.map { item($0, lesson: lesson, reviewable: false) }
        if !lesson.isAboutBooks,
           let other = library.lessons
            .filter({ $0.era != lesson.era && !$0.isAboutBooks && store.isPassed($0.id) })
            .randomElement() {
            own.append(beforeAfter(lesson, other))
        }
        return reminders + own.shuffled()
    }

    /// The test at the end of an era: questions from all its lessons, its books, and the order of time.
    static func exam(_ eraID: String, store: Store) -> [QuizItem] {
        let lessons = library.lessons(in: eraID)
        var pool = lessons.flatMap { lesson in lesson.questions.map { item($0, lesson: lesson, reviewable: true) } }.shuffled()
        var picked: [QuizItem] = []
        // At least one question per lesson, then fill up to 12.
        for lesson in lessons {
            if let i = pool.firstIndex(where: { $0.lessonID == lesson.id }) { picked.append(pool.remove(at: i)) }
        }
        picked += pool.prefix(max(0, 12 - picked.count))
        var extra: [QuizItem] = []
        if let story = lessons.filter({ !$0.isAboutBooks }).randomElement(), let q = whichBook(story) { extra.append(q) }
        extra += library.books.filter { $0.era == eraID }.shuffled().prefix(2).compactMap { bookPhrase($0) }
        if let mine = lessons.filter({ !$0.isAboutBooks }).randomElement(),
           let other = library.lessons.filter({ $0.era != eraID && !$0.isAboutBooks && store.isPassed($0.id) }).randomElement() {
            extra.append(beforeAfter(mine, other))
        }
        return (picked + extra).shuffled()
    }

    static func review(_ ids: [String]) -> [QuizItem] {
        ids.compactMap { id in
            library.question(id).map { item($0.question, lesson: $0.lesson, reviewable: true) }
        }
    }

    /// Questions for the game: only questions with answers to touch (no ordering), from the chosen part of
    /// the Bible, mixed with questions about books, eras and the order of time.
    static func game(_ scope: Scope, count: Int, store: Store) -> [QuizItem] {
        let lessons: [Lesson]
        let books: [Book]
        switch scope {
        case .learned:
            let learned = library.lessons.filter { store.isPassed($0.id) }
            lessons = learned
            let eras = Set(learned.map(\.era))
            books = library.books.filter { book in eras.contains(book.era) }
        case .era(let id):
            lessons = library.lessons(in: id)
            books = library.books.filter { $0.era == id }
        case .everything:
            lessons = library.lessons
            books = library.books
        }
        var pool: [QuizItem] = []
        for lesson in lessons {
            pool += lesson.questions.filter { $0.kind != .order }.map { item($0, lesson: lesson, reviewable: true) }
            if let q = whichEra(lesson) { pool.append(q) }
            if let q = whichBook(lesson) { pool.append(q) }
        }
        pool += books.compactMap { bookPhrase($0) }
        let stories = lessons.filter { !$0.isAboutBooks }
        for _ in 0..<min(6, stories.count / 2) {
            if let a = stories.randomElement(), let b = stories.filter({ $0.era != a.era }).randomElement() {
                pool.append(beforeAfter(a, b))
            }
        }
        var seen = Set<String>()
        return pool.shuffled().filter { seen.insert($0.id).inserted }.prefix(count).map { $0 }
    }

    // MARK: Questions made from the content

    /// True when the text contains the book's own name (« Samuel » in « 1 Samuel »).
    private static func gives(_ book: Book, away text: String) -> Bool {
        let text = text.lowercased()
        return book.name.lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { $0.count >= 4 && !["lettre", "selon", "saint", "évangile"].contains($0) }
            .contains { text.contains($0) }
    }

    /// « Which came first? » between two stories of different eras.
    static func beforeAfter(_ a: Lesson, _ b: Lesson) -> QuizItem {
        let first = library.position(a.id) < library.position(b.id) ? a : b
        let options = [a.title, b.title].shuffled()
        return QuizItem(id: "auto.order.\(a.id).\(b.id)", prompt: "Qu'est-ce qui se passe en premier ?",
                        kind: .choice(options: options, correct: options.firstIndex(of: first.title) ?? 0),
                        lessonID: nil, reviewable: false, counts: true)
    }

    /// Only for a story found in one book, when its title does not already give the book away.
    static func whichBook(_ lesson: Lesson) -> QuizItem? {
        guard !lesson.isAboutBooks, lesson.books.count == 1, let main = library.book(lesson.books[0]),
              !gives(main, away: lesson.title) else { return nil }
        let position = library.eraPosition(main.era)
        let others = library.books
            .filter { !lesson.books.contains($0.id) && $0.testament == main.testament }
            .sorted { abs(library.eraPosition($0.era) - position) < abs(library.eraPosition($1.era) - position) }
            .prefix(8).shuffled().prefix(3)
        let options = ([main.name] + others.map(\.name)).shuffled()
        return QuizItem(id: "auto.book.\(lesson.id)", prompt: "Dans quel livre se trouve « \(lesson.title) » ?",
                        kind: .choice(options: options, correct: options.firstIndex(of: main.name) ?? 0),
                        lessonID: lesson.id, reviewable: false, counts: true)
    }

    static func whichEra(_ lesson: Lesson) -> QuizItem? {
        guard !lesson.isAboutBooks, let era = library.era(lesson.era) else { return nil }
        let others = library.erasWithLessons
            .filter { $0.id != era.id }
            .sorted { abs($0.number - era.number) < abs($1.number - era.number) }
            .prefix(4).shuffled().prefix(3)
        let options = ([era.title] + others.map(\.title)).shuffled()
        return QuizItem(id: "auto.era.\(lesson.id)", prompt: "À quelle époque se passe « \(lesson.title) » ?",
                        kind: .choice(options: options, correct: options.firstIndex(of: era.title) ?? 0),
                        lessonID: lesson.id, reviewable: false, counts: true)
    }

    /// « Which book? » from its one-line summary (skipped when the summary gives the name away).
    static func bookPhrase(_ book: Book) -> QuizItem? {
        guard !gives(book, away: book.phrase) else { return nil }
        let sameGroup = library.books(inGroup: book.group).filter { $0.id != book.id }
        let pool = sameGroup.count >= 3 ? sameGroup : library.books.filter { $0.id != book.id && $0.testament == book.testament }
        let options = ([book.name] + pool.shuffled().prefix(3).map(\.name)).shuffled()
        return QuizItem(id: "auto.phrase.\(book.id)", prompt: "Quel livre ? « \(book.phrase) »",
                        kind: .choice(options: options, correct: options.firstIndex(of: book.name) ?? 0),
                        lessonID: nil, reviewable: false, counts: true)
    }
}

/// A session of questions: a question missed comes back a little later, until it is right. Only the first
/// try counts for the score.
@MainActor
@Observable
final class QuizRun {
    struct Feedback {
        let correct: Bool
        let chosen: Int?
        let order: [String]?
    }

    private(set) var queue: [QuizItem]
    private(set) var position = 0
    private(set) var feedback: Feedback?
    private(set) var firstTry: [String: Bool] = [:]
    private(set) var solved: Set<String> = []
    let uniqueIDs: [String]
    private let onFirstAnswer: @MainActor (QuizItem, Bool) -> Void

    init(items: [QuizItem], onFirstAnswer: @escaping @MainActor (QuizItem, Bool) -> Void = { _, _ in }) {
        queue = items
        uniqueIDs = items.map(\.id)
        self.onFirstAnswer = onFirstAnswer
    }

    var current: QuizItem? { position < queue.count ? queue[position] : nil }
    var finished: Bool { position >= queue.count }
    var progress: Double { uniqueIDs.isEmpty ? 1 : Double(solved.count) / Double(uniqueIDs.count) }

    private var counting: [QuizItem] {
        var seen = Set<String>()
        return queue.filter { $0.counts && seen.insert($0.id).inserted }
    }

    /// Percentage right on the first try, for the questions that count.
    var score: Int {
        let items = counting
        guard !items.isEmpty else { return 100 }
        let right = items.filter { firstTry[$0.id] == true }.count
        return Int((Double(right) * 100 / Double(items.count)).rounded())
    }

    var rightCount: Int { counting.filter { firstTry[$0.id] == true }.count }
    var countingTotal: Int { counting.count }
    var missedItems: [QuizItem] { counting.filter { firstTry[$0.id] == false } }
    var missed: Set<String> { Set(firstTry.filter { !$0.value }.keys) }

    func choose(_ index: Int) {
        guard let item = current, feedback == nil, case .choice(_, let correct) = item.kind else { return }
        settle(item, correct: index == correct, feedback: Feedback(correct: index == correct, chosen: index, order: nil))
    }

    func submitOrder(_ order: [String]) {
        guard let item = current, feedback == nil, case .order(let items, _) = item.kind else { return }
        let right = order == items
        settle(item, correct: right, feedback: Feedback(correct: right, chosen: nil, order: order))
    }

    private func settle(_ item: QuizItem, correct: Bool, feedback: Feedback) {
        if firstTry[item.id] == nil {
            firstTry[item.id] = correct
            onFirstAnswer(item, correct)
        }
        if correct {
            solved.insert(item.id)
        } else {
            // Asked again a few questions later, with the answers in a new order.
            let again = reshuffled(item)
            queue.insert(again, at: min(position + 3, queue.count))
        }
        self.feedback = feedback
    }

    private func reshuffled(_ item: QuizItem) -> QuizItem {
        switch item.kind {
        case .choice(let options, let correct):
            if options == ["Vrai", "Faux"] { return item }
            let right = options[correct]
            let shuffled = options.shuffled()
            return QuizItem(id: item.id, prompt: item.prompt, kind: .choice(options: shuffled, correct: shuffled.firstIndex(of: right) ?? 0),
                            lessonID: item.lessonID, reviewable: item.reviewable, counts: item.counts)
        case .order(let items, _):
            return QuizItem(id: item.id, prompt: item.prompt, kind: .order(items: items, shuffled: items.shuffled()),
                            lessonID: item.lessonID, reviewable: item.reviewable, counts: item.counts)
        }
    }

    func next() {
        feedback = nil
        position += 1
    }
}
