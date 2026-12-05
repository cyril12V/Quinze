import Foundation
import Observation

/// What the user has learned, saved on the phone (Documents/graphi-progress.json).
struct SavedState: Codable {
    struct LessonRecord: Codable {
        var best: Int
        var attempts: Int
        var passed: Bool
    }

    struct ReviewItem: Codable {
        var box: Int
        var due: Date
    }

    var lessons: [String: LessonRecord] = [:]
    /// Best score of each era's test, and the eras whose test is passed.
    var examBest: [String: Int] = [:]
    var passedEras: [String] = []
    /// Spaced review: every question of a passed lesson comes back, sooner when it was missed.
    var reviews: [String: ReviewItem] = [:]
    var streak = 0
    var lastDay: String?
    var gameBest = 0
    var gamesPlayed = 0
    /// Score needed to pass a lesson (80 or 90). An era's test always needs 90.
    var threshold = 80
    var welcomed = false
}

/// Where the user is in the path.
enum NextStep: Equatable {
    case lesson(String)
    case exam(String)
    case done
}

@MainActor
@Observable
final class Store {
    static let shared = Store()
    static let examThreshold = 90
    /// Days before a question comes back, by box.
    private static let intervals = [1, 3, 7, 14, 30, 60]

    private(set) var state = SavedState()
    private let library = Library.shared

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("graphi-progress.json")
    }

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(SavedState.self, from: data) {
            state = saved
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: Path

    func isPassed(_ lessonID: String) -> Bool { state.lessons[lessonID]?.passed == true }
    func best(_ lessonID: String) -> Int? { state.lessons[lessonID]?.best }
    func isEraPassed(_ eraID: String) -> Bool { state.passedEras.contains(eraID) }

    /// A lesson opens when the one before is passed, and, at the start of a new era, when the test of the
    /// previous era is passed.
    func isUnlocked(_ lesson: Lesson) -> Bool {
        guard let previous = library.previous(lesson) else { return true }
        guard isPassed(previous.id) else { return false }
        return previous.era == lesson.era || isEraPassed(previous.era)
    }

    func isExamUnlocked(_ eraID: String) -> Bool {
        let lessons = library.lessons(in: eraID)
        return !lessons.isEmpty && lessons.allSatisfy { isPassed($0.id) }
    }

    var nextStep: NextStep {
        for era in library.erasWithLessons {
            if let lesson = library.lessons(in: era.id).first(where: { !isPassed($0.id) }) { return .lesson(lesson.id) }
            if !isEraPassed(era.id) { return .exam(era.id) }
        }
        return .done
    }

    var passedCount: Int { library.lessons.filter { isPassed($0.id) }.count }

    var threshold: Int { state.threshold }

    func setThreshold(_ value: Int) {
        state.threshold = value
        save()
    }

    func markWelcomed() {
        state.welcomed = true
        save()
    }

    /// Saves a lesson's result. Returns true when it is passed. A passed lesson puts its questions into review:
    /// those missed come back tomorrow, the others in three days.
    @discardableResult
    func recordLesson(_ lessonID: String, score: Int, missed: Set<String>, questions: [String]) -> Bool {
        let passed = score >= state.threshold
        var record = state.lessons[lessonID] ?? SavedState.LessonRecord(best: 0, attempts: 0, passed: false)
        record.attempts += 1
        record.best = max(record.best, score)
        record.passed = record.passed || passed
        state.lessons[lessonID] = record
        if passed {
            for id in questions {
                if missed.contains(id) {
                    state.reviews[id] = SavedState.ReviewItem(box: 0, due: day(after: 1))
                } else if state.reviews[id] == nil {
                    state.reviews[id] = SavedState.ReviewItem(box: 1, due: day(after: 3))
                }
            }
        }
        markDay()
        save()
        return passed
    }

    @discardableResult
    func recordExam(_ eraID: String, score: Int) -> Bool {
        state.examBest[eraID] = max(state.examBest[eraID] ?? 0, score)
        let passed = score >= Self.examThreshold
        if passed && !state.passedEras.contains(eraID) { state.passedEras.append(eraID) }
        markDay()
        save()
        return passed
    }

    // MARK: Review

    func dueReviews(limit: Int = 12) -> [String] {
        let now = Date()
        return state.reviews
            .filter { $0.value.due <= now && library.question($0.key) != nil }
            .sorted { $0.value.due < $1.value.due }
            .prefix(limit)
            .map { $0.key }
    }

    var dueCount: Int { dueReviews(limit: 999).count }

    /// A question answered right goes up a box and comes back later; a missed one goes back to box 0.
    func recordReview(_ questionID: String, correct: Bool) {
        guard var item = state.reviews[questionID] else {
            if !correct, library.question(questionID) != nil {
                state.reviews[questionID] = SavedState.ReviewItem(box: 0, due: day(after: 1))
                save()
            }
            return
        }
        if correct {
            item.box = min(item.box + 1, Self.intervals.count - 1)
            item.due = day(after: Self.intervals[item.box])
        } else {
            item.box = 0
            item.due = day(after: 1)
        }
        state.reviews[questionID] = item
        save()
    }

    func finishReview() {
        markDay()
        save()
    }

    // MARK: Game

    /// Returns true for a new record.
    @discardableResult
    func recordGame(score: Int) -> Bool {
        state.gamesPlayed += 1
        let record = score > state.gameBest
        if record { state.gameBest = score }
        save()
        return record
    }

    // MARK: Days

    var streak: Int {
        guard let last = state.lastDay else { return 0 }
        return last == key(Date()) || last == key(day(after: -1)) ? state.streak : 0
    }

    var doneToday: Bool { state.lastDay == key(Date()) }

    private func markDay() {
        let today = key(Date())
        guard state.lastDay != today else { return }
        state.streak = state.lastDay == key(day(after: -1)) ? state.streak + 1 : 1
        state.lastDay = today
    }

    private func day(after days: Int) -> Date {
        let start = Calendar.current.startOfDay(for: Date())
        return Calendar.current.date(byAdding: .day, value: days, to: start) ?? start
    }

    private func key(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    func reset() {
        let threshold = state.threshold
        state = SavedState()
        state.threshold = threshold
        state.welcomed = true
        save()
    }
}
