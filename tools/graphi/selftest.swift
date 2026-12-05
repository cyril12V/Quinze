import Foundation

/// Runs the app's own code (Model, Store, Quiz) on the real bible.json:
/// the content loads, every lesson opens in turn, the tests at the end of each era open the next one,
/// a failed lesson stays closed, and every generated question is well formed.
@main
struct SelfTest {
    @MainActor static var failures = 0

    @MainActor static func check(_ ok: Bool, _ message: String) {
        if !ok {
            failures += 1
            print("ÉCHEC : \(message)")
        }
    }

    /// Answers every question right (or wrong, for the first `wrong` questions that count).
    @MainActor static func play(_ items: [QuizItem], wrong: Int = 0) -> QuizRun {
        let run = QuizRun(items: items)
        var mistakes = 0
        var guard_ = 0
        while let item = run.current, guard_ < 500 {
            guard_ += 1
            switch item.kind {
            case .choice(let options, let correct):
                check(options.indices.contains(correct), "\(item.id) : bonne réponse hors des choix")
                check(Set(options).count == options.count, "\(item.id) : deux choix identiques \(options)")
                if item.counts && mistakes < wrong && run.firstTry[item.id] == nil {
                    mistakes += 1
                    run.choose((correct + 1) % options.count)
                } else {
                    run.choose(correct)
                }
            case .order(let items, let shuffled):
                check(Set(items) == Set(shuffled), "\(item.id) : ordre mélangé incomplet")
                run.submitOrder(items)
            }
            run.next()
        }
        check(run.finished, "la séance ne se termine pas")
        return run
    }

    @MainActor static func main() {
        let library = Library.shared
        print("Contenu : \(library.eras.count) époques, \(library.lessons.count) leçons, \(library.books.count) livres")
        check(library.eras.count == 14, "14 époques attendues")
        check(library.lessons.count >= 59, "au moins 59 leçons")
        check(library.books.count == 73, "73 livres attendus")
        for lesson in library.lessons {
            check(library.era(lesson.era) != nil, "\(lesson.id) : époque inconnue")
            check(lesson.books.allSatisfy { library.book($0) != nil }, "\(lesson.id) : livre inconnu")
        }

        let store = Store.shared
        store.reset()
        store.setThreshold(80)

        // A lesson failed stays closed, and the questions missed come back in the same session.
        let first = library.lessons[0]
        check(store.isUnlocked(first), "la première leçon doit être ouverte")
        check(!store.isUnlocked(library.lessons[1]), "la deuxième leçon doit être fermée au départ")
        let items = QuizBuilder.lesson(first, store: store)
        let failed = play(items, wrong: 3)
        check(failed.queue.count == items.count + 3, "3 erreurs doivent ajouter 3 questions (\(failed.queue.count) pour \(items.count))")
        check(failed.score < 80, "3 erreurs sur \(items.count) doivent faire moins de 80 % (\(failed.score))")
        let passedFirst = store.recordLesson(first.id, score: failed.score, missed: failed.missed, questions: first.questions.map(\.id))
        check(!passedFirst, "la leçon ratée ne doit pas être validée")
        check(!store.isUnlocked(library.lessons[1]), "la leçon suivante doit rester fermée")

        // The whole path, all right.
        var lessons = 0, exams = 0, steps = 0
        while steps < 200 {
            steps += 1
            switch store.nextStep {
            case .lesson(let id):
                guard let lesson = library.lesson(id) else { check(false, "leçon \(id) introuvable"); return }
                check(store.isUnlocked(lesson), "\(id) devrait être ouverte")
                let items = QuizBuilder.lesson(lesson, store: store)
                check(items.filter(\.counts).count >= 6, "\(id) : trop peu de questions")
                let run = play(items)
                check(run.score == 100, "\(id) : tout juste doit donner 100 %")
                check(store.recordLesson(id, score: run.score, missed: run.missed, questions: lesson.questions.map(\.id)), "\(id) non validée")
                lessons += 1
            case .exam(let eraID):
                check(store.isExamUnlocked(eraID), "contrôle \(eraID) devrait être ouvert")
                if let next = library.lessons.first(where: { !store.isPassed($0.id) }) {
                    check(!store.isUnlocked(next), "\(next.id) doit attendre le contrôle de \(eraID)")
                }
                let items = QuizBuilder.exam(eraID, store: store)
                check(items.count >= 10, "contrôle \(eraID) : \(items.count) questions seulement")
                let low = play(items, wrong: 2)
                check(!store.recordExam(eraID, score: low.score), "contrôle \(eraID) : \(low.score) % ne doit pas suffire")
                let run = play(QuizBuilder.exam(eraID, store: store))
                check(store.recordExam(eraID, score: run.score), "contrôle \(eraID) non validé")
                exams += 1
            case .done:
                steps = 999
            }
        }
        print("Parcours : \(lessons) leçons et \(exams) contrôles validés")
        check(lessons == library.lessons.count, "toutes les leçons doivent être faites")
        check(exams == library.erasWithLessons.count, "un contrôle par époque")
        check(!store.state.reviews.isEmpty, "les leçons validées doivent remplir les révisions")

        // Games on each scope.
        var scopes: [Scope] = [.learned, .everything]
        scopes += library.erasWithLessons.map { Scope.era($0.id) }
        for scope in scopes {
            let items = QuizBuilder.game(scope, count: 30, store: store)
            check(items.count >= 10, "jeu \(scope) : \(items.count) questions")
            check(items.allSatisfy(\.isChoice), "jeu \(scope) : question à remettre dans l'ordre")
            check(Set(items.map(\.id)).count == items.count, "jeu \(scope) : question en double")
            _ = play(items)
        }

        // Questions made from the content: never give the answer away.
        var made = 0
        for book in library.books {
            if let q = QuizBuilder.bookPhrase(book) {
                made += 1
                check(!q.prompt.contains(book.name), "\(book.id) : la phrase donne le nom")
                _ = play([q])
            }
        }
        for lesson in library.lessons {
            if let q = QuizBuilder.whichBook(lesson) { _ = play([q]) }
            if let q = QuizBuilder.whichEra(lesson) { _ = play([q]) }
        }
        print("Questions sur les livres : \(made) sur \(library.books.count)")
        for sample in library.lessons.shuffled().prefix(4) {
            if let q = QuizBuilder.whichBook(sample) { print("  • \(q.prompt) → \(q.correctText)") }
            if let q = QuizBuilder.whichEra(sample) { print("  • \(q.prompt) → \(q.correctText)") }
        }
        for book in library.books.shuffled().prefix(3) {
            if let q = QuizBuilder.bookPhrase(book) { print("  • \(q.prompt) → \(q.correctText)") }
        }
        store.reset()

        if failures > 0 {
            print("\(failures) échec(s)")
            exit(1)
        }
        print("Tout est bon.")
    }
}
