import Foundation

/// One question of the « carte du moment » (widget and home screen).
struct FlashCard: Identifiable, Hashable, Sendable {
    let id: String
    let category: Int
    let question: String
    let answer: String
    let more: String?

    var categoryName: String {
        FlashDeck.categories.indices.contains(category) ? FlashDeck.categories[category] : ""
    }
}

/// What the user knows of each card. Shared by the app and the widget through the App Group, so that a card
/// answered on the home screen is answered everywhere.
struct FlashState: Codable, Equatable, Sendable {
    struct Progress: Codable, Equatable, Sendable {
        /// 0 = missed (comes back in 20 minutes) … 5 = well known (comes back in three weeks).
        var box: Int
        var due: Date
        var seen: Int
        var right: Int
    }

    var cards: [String: Progress] = [:]
    var currentID: String?
    var revealed = false
    /// New cards shown today, to bring them in a few at a time.
    var newDay = ""
    var newToday = 0
    var answeredDay = ""
    var answeredToday = 0

    static let key = "nofri.cards.v1"

    static func load() -> FlashState {
        guard let defaults = UserDefaults(suiteName: AppGroup.identifier),
              let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(FlashState.self, from: data) else { return FlashState() }
        return value
    }

    func save() {
        guard let defaults = UserDefaults(suiteName: AppGroup.identifier),
              let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

/// Spaced repetition: a card missed comes back 20 minutes later, then the gaps grow each time it is known
/// (3 hours, 1 day, 3 days, 1 week, 3 weeks). Ten new cards a day at most.
enum FlashEngine {
    static let newPerDay = 10
    static let intervals: [TimeInterval] = [20 * 60, 3 * 3600, 86_400, 3 * 86_400, 7 * 86_400, 21 * 86_400]
    /// A card is « sue » from this box on (seen right at least three times in a row).
    static let knownBox = 3

    /// The deck mixed by category (one of each in turn), so that two cards in a row are about different things.
    static let order: [FlashCard] = {
        let groups = FlashDeck.categories.indices.map { c in FlashDeck.cards.filter { $0.category == c } }
        var result: [FlashCard] = []
        var i = 0
        while result.count < FlashDeck.cards.count {
            for group in groups where i < group.count { result.append(group[i]) }
            i += 1
        }
        return result
    }()

    private static let index: [String: FlashCard] = Dictionary(uniqueKeysWithValues: FlashDeck.cards.map { ($0.id, $0) })

    static func card(_ id: String?) -> FlashCard? { id.flatMap { index[$0] } }

    static func day(_ date: Date) -> String { NofriWidgetData.isoDay(date) }

    /// The card to show now, chosen if there is none yet. A card shown ahead of time (nothing else was waiting)
    /// gives way as soon as a card is due or a new one may come, unless its answer is already open.
    @discardableResult
    static func current(_ state: inout FlashState, now: Date) -> FlashCard {
        if let card = card(state.currentID) {
            let early = state.cards[card.id].map { $0.due > now } ?? false
            if !early || state.revealed || !somethingWaits(state, now: now, besides: card.id) { return card }
        }
        return pickNext(&state, now: now, after: nil)
    }

    private static func somethingWaits(_ state: FlashState, now: Date, besides id: String) -> Bool {
        if state.cards.contains(where: { $0.key != id && index[$0.key] != nil && $0.value.due <= now }) { return true }
        let quotaLeft = state.newDay != day(now) || state.newToday < newPerDay
        return quotaLeft && order.contains { state.cards[$0.id] == nil }
    }

    static func reveal(_ state: inout FlashState, now: Date) {
        current(&state, now: now)
        state.revealed = true
    }

    /// The user says whether they knew the answer: the card moves box, and the next one comes.
    static func grade(_ state: inout FlashState, knew: Bool, now: Date) {
        let card = current(&state, now: now)
        var progress = state.cards[card.id] ?? FlashState.Progress(box: -1, due: now, seen: 0, right: 0)
        progress.box = knew ? min(max(progress.box, 0) + 1, intervals.count - 1) : 0
        progress.due = now.addingTimeInterval(intervals[progress.box])
        progress.seen += 1
        if knew { progress.right += 1 }
        state.cards[card.id] = progress
        let today = day(now)
        if state.answeredDay != today {
            state.answeredDay = today
            state.answeredToday = 0
        }
        state.answeredToday += 1
        pickNext(&state, now: now, after: card.id)
    }

    /// Cards due first (the oldest first), then a new card while today's quota lasts, then the card that comes
    /// back soonest, so that there is always something to answer.
    @discardableResult
    static func pickNext(_ state: inout FlashState, now: Date, after last: String?) -> FlashCard {
        let today = day(now)
        if state.newDay != today {
            state.newDay = today
            state.newToday = 0
        }
        state.revealed = false
        let seen = state.cards
            .filter { index[$0.key] != nil && $0.key != last }
            .sorted { $0.value.due < $1.value.due }
        if let due = seen.first(where: { $0.value.due <= now }), let card = index[due.key] {
            state.currentID = card.id
            return card
        }
        if state.newToday < newPerDay, let fresh = order.first(where: { state.cards[$0.id] == nil && $0.id != last }) {
            state.newToday += 1
            state.currentID = fresh.id
            return fresh
        }
        if let soonest = seen.first, let card = index[soonest.key] {
            state.currentID = card.id
            return card
        }
        let fallback = order.first(where: { $0.id != last }) ?? order[0]
        if state.cards[fallback.id] == nil { state.newToday += 1 }
        state.currentID = fallback.id
        return fallback
    }

    // MARK: Numbers for the screens

    static func dueCount(_ state: FlashState, now: Date) -> Int {
        state.cards.filter { index[$0.key] != nil && $0.value.due <= now }.count
    }

    static func seenCount(_ state: FlashState) -> Int { state.cards.keys.filter { index[$0] != nil }.count }

    static func knownCount(_ state: FlashState) -> Int {
        state.cards.filter { index[$0.key] != nil && $0.value.box >= knownBox }.count
    }

    static func isKnown(_ id: String, in state: FlashState) -> Bool { (state.cards[id]?.box ?? -1) >= knownBox }
}

/// Load, change, save: used by the widget buttons and by the app.
enum FlashStore {
    static func update(_ change: (inout FlashState) -> Void) -> FlashState {
        var state = FlashState.load()
        change(&state)
        state.save()
        return state
    }

    static func reveal() {
        _ = update { FlashEngine.reveal(&$0, now: .now) }
    }

    static func grade(knew: Bool) {
        _ = update { FlashEngine.grade(&$0, knew: knew, now: .now) }
    }
}
