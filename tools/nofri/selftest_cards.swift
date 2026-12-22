import Foundation

/// Runs the real card engine (Flashcards.swift, FlashDeck.swift): a missed card comes back after 20 minutes,
/// ten new cards a day, no early card while others are waiting, and after some weeks every card has been seen.
@main
struct CardsSelfTest {
    nonisolated(unsafe) static var failures = 0

    static func check(_ ok: Bool, _ message: String) {
        if !ok {
            failures += 1
            print("ÉCHEC : \(message)")
        }
    }

    static func main() {
        let cards = FlashDeck.cards
        print("Cartes : \(cards.count) en \(FlashDeck.categories.count) catégories")
        check(cards.count >= 100, "au moins 100 cartes")
        check(Set(cards.map(\.id)).count == cards.count, "identifiants uniques")
        check(FlashEngine.order.count == cards.count, "l'ordre mélangé garde toutes les cartes")
        check(Set(FlashEngine.order.prefix(FlashDeck.categories.count).map(\.category)).count == FlashDeck.categories.count,
              "les premières cartes passent par toutes les catégories")

        // First day.
        let calendar = Calendar.current
        let start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))!
        var state = FlashState()
        let first = FlashEngine.current(&state, now: start)
        check(state.newToday == 1, "la première carte compte comme nouvelle")
        FlashEngine.reveal(&state, now: start)
        check(state.revealed, "« Voir la réponse » montre la réponse")
        FlashEngine.grade(&state, knew: false, now: start)
        check(!state.revealed, "la carte suivante arrive sans sa réponse")
        check(state.currentID != first.id, "la carte ratée ne revient pas tout de suite")
        check(state.cards[first.id]?.box == 0, "carte ratée : boîte 0")
        for _ in 0..<9 { FlashEngine.grade(&state, knew: true, now: start) }
        check(state.newToday == 10, "dix nouvelles cartes le premier jour (\(state.newToday))")
        check(state.currentID == first.id, "quota atteint : on revoit la carte qui revient le plus tôt")
        FlashEngine.grade(&state, knew: true, now: start)

        // 25 minutes later: the missed card is due again… it was answered early above, so check with a new miss.
        var later = start.addingTimeInterval(60)
        let missed = FlashEngine.current(&state, now: later)
        FlashEngine.grade(&state, knew: false, now: later)
        later = later.addingTimeInterval(25 * 60)
        FlashEngine.pickNext(&state, now: later, after: nil)
        check(state.currentID == missed.id, "une carte ratée revient après 20 minutes")

        // Forty days of use: morning, noon and evening.
        var seed: UInt64 = 42
        func knew() -> Bool {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return (seed >> 33) % 100 < 75
        }
        state = FlashState()
        var earlyWhileWaiting = 0
        for dayNumber in 0..<40 {
            let day = calendar.date(byAdding: .day, value: dayNumber, to: start)!
            for (hour, answers) in [(9, 15), (13, 6), (20, 8)] {
                var now = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
                for _ in 0..<answers {
                    let card = FlashEngine.current(&state, now: now)
                    if let progress = state.cards[card.id], progress.due > now {
                        let others = state.cards.filter { $0.key != card.id && $0.value.due <= now }.count
                        if others > 0 { earlyWhileWaiting += 1 }
                    }
                    FlashEngine.reveal(&state, now: now)
                    FlashEngine.grade(&state, knew: knew(), now: now)
                    now = now.addingTimeInterval(90)
                }
            }
        }
        let seen = FlashEngine.seenCount(state)
        let known = FlashEngine.knownCount(state)
        print("Après 40 jours : \(seen) cartes vues, \(known) sues, \(FlashEngine.dueCount(state, now: start.addingTimeInterval(40 * 86_400))) à revoir")
        check(seen == cards.count, "toutes les cartes vues en 40 jours (\(seen))")
        check(known > cards.count / 2, "plus de la moitié sues (\(known))")
        check(earlyWhileWaiting == 0, "\(earlyWhileWaiting) cartes montrées en avance alors que d'autres attendaient")
        let shown = state.cards.values.map(\.seen)
        print("Chaque carte vue entre \(shown.min() ?? 0) et \(shown.max() ?? 0) fois")
        check((shown.min() ?? 0) >= 3, "chaque carte revient au moins 3 fois")

        // Saved and read back through the App Group defaults.
        state.save()
        check(FlashState.load() == state, "l'état se relit tel quel")

        if failures > 0 {
            print("\(failures) échec(s)")
            exit(1)
        }
        print("Tout est bon.")
    }
}
