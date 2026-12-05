import SwiftUI

/// « Jeu » : a quiz-show to train: 20 seconds per question, more points the faster you answer, a bonus for
/// answers in a row.
struct GameView: View {
    @Environment(Store.self) private var store
    @State private var scope = Scope.learned
    @State private var count = 10
    @State private var game: GameRun?
    private let library = Library.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Le jeu").font(Typo.title(32)).foregroundStyle(Palette.ink)
                    Text("20 secondes par question. Plus tu réponds vite, plus tu gagnes de points, avec un bonus pour les bonnes réponses d'affilée.")
                        .font(Typo.caption).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 12)
                HStack(spacing: 12) {
                    stat("Record", "\(store.state.gameBest)")
                    stat("Parties", "\(store.state.gamesPlayed)")
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Sur quoi")
                    scopeRow(.learned, title: "Ce que j'ai appris",
                             detail: store.passedCount == 0 ? "Rien encore : fais ta première leçon" : "\(store.passedCount) leçons et leurs livres",
                             enabled: store.passedCount > 0)
                    scopeRow(.everything, title: "Toute la Bible", detail: "Même ce que tu n'as pas encore vu", enabled: true)
                    ForEach(library.erasWithLessons) { era in
                        scopeRow(.era(era.id), title: era.title, detail: era.dates, enabled: true)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Combien de questions")
                    Picker("Questions", selection: $count) {
                        Text("10").tag(10)
                        Text("20").tag(20)
                        Text("30").tag(30)
                    }
                    .pickerStyle(.segmented)
                }
                PrimaryButton(title: "Jouer", icon: "play.fill") {
                    let items = QuizBuilder.game(scope, count: count, store: store)
                    if !items.isEmpty { game = GameRun(items: items) }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if store.passedCount == 0 { scope = .everything } }
        .fullScreenCover(item: $game) { run in
            GamePlayView(run: run) { game = nil } replay: {
                let items = QuizBuilder.game(scope, count: count, store: store)
                game = items.isEmpty ? nil : GameRun(items: items)
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(Palette.muted)
            Text(value).font(Typo.title(24).monospacedDigit()).foregroundStyle(Palette.ink)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func scopeRow(_ value: Scope, title: String, detail: String, enabled: Bool) -> some View {
        Button { if enabled { scope = value } } label: {
            HStack(spacing: 12) {
                Image(systemName: scope == value ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(scope == value ? Palette.accent : Palette.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(enabled ? Palette.ink : Palette.muted)
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(Palette.muted)
                }
                Spacer()
            }
            .padding(14)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(scope == value ? Palette.accent : Palette.line, lineWidth: scope == value ? 2 : 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// One game in progress.
@MainActor
@Observable
final class GameRun: Identifiable {
    static let limit: Double = 20

    enum Phase: Equatable {
        case countdown
        case question
        case reveal(chosen: Int?, gained: Int)
        case end
    }

    nonisolated let id = UUID()
    let items: [QuizItem]
    private(set) var index = 0
    private(set) var phase = Phase.countdown
    private(set) var score = 0
    private(set) var streak = 0
    private(set) var bestStreak = 0
    private(set) var right = 0
    private(set) var missed: [QuizItem] = []
    private(set) var started = Date()

    init(items: [QuizItem]) { self.items = items }

    var current: QuizItem? { index < items.count ? items[index] : nil }

    func begin() {
        started = Date()
        phase = .question
    }

    func remaining(at now: Date) -> Double { max(0, Self.limit - now.timeIntervalSince(started)) }

    func answer(_ chosen: Int?) {
        guard phase == .question, let item = current, case .choice(_, let correct) = item.kind else { return }
        let left = remaining(at: Date())
        var gained = 0
        if chosen == correct {
            streak += 1
            bestStreak = max(bestStreak, streak)
            right += 1
            let speed = Int((500 * left / Self.limit / 10).rounded()) * 10
            gained = 500 + speed + min(max(streak - 1, 0) * 100, 500)
            score += gained
        } else {
            streak = 0
            missed.append(item)
        }
        // Only what has been learned enters the review.
        if item.reviewable, let lessonID = item.lessonID, Store.shared.isPassed(lessonID) {
            Store.shared.recordReview(item.id, correct: chosen == correct)
        }
        phase = .reveal(chosen: chosen, gained: gained)
    }

    func next() {
        index += 1
        if index >= items.count {
            phase = .end
        } else {
            started = Date()
            phase = .question
        }
    }
}

struct GamePlayView: View {
    @Environment(Store.self) private var store
    let run: GameRun
    let close: () -> Void
    let replay: () -> Void
    @State private var countdown = 3
    @State private var record = false

    /// Four colours and four signs, so an answer can be found at a glance.
    private let tiles: [(color: Color, icon: String)] = [
        (Color(red: 0.70, green: 0.23, blue: 0.28), "flame.fill"),
        (Color(red: 0.12, green: 0.48, blue: 0.55), "drop.fill"),
        (Color(red: 0.85, green: 0.60, blue: 0.15), "star.fill"),
        (Color(red: 0.35, green: 0.55, blue: 0.23), "leaf.fill")
    ]

    var body: some View {
        ZStack {
            Color(red: 0.18, green: 0.08, blue: 0.10).ignoresSafeArea()
            switch run.phase {
            case .countdown:
                VStack(spacing: 16) {
                    Text("Prêt ?").font(Typo.title(28)).foregroundStyle(.white.opacity(0.8))
                    Text("\(countdown)").font(.system(size: 120, weight: .heavy, design: .rounded)).foregroundStyle(Palette.gold)
                        .contentTransition(.numericText())
                }
                .task {
                    for n in stride(from: 3, through: 1, by: -1) {
                        withAnimation { countdown = n }
                        try? await Task.sleep(for: .seconds(0.8))
                    }
                    run.begin()
                }
            case .question, .reveal:
                if let item = run.current { questionScreen(item) }
            case .end:
                endScreen
            }
        }
        .preferredColorScheme(.dark)
    }

    private func questionScreen(_ item: QuizItem) -> some View {
        VStack(spacing: 16) {
            HStack {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 36)
                }
                .accessibilityLabel("Quitter le jeu")
                Text("\(run.index + 1) / \(run.items.count)").font(.system(size: 15, weight: .bold).monospacedDigit())
                Spacer()
                if run.streak >= 2 {
                    Label("\(run.streak)", systemImage: "flame.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Palette.gold)
                }
                Text("\(run.score)").font(.system(size: 17, weight: .heavy).monospacedDigit())
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.white.opacity(0.12), in: Capsule())
            }
            .foregroundStyle(.white)
            timer
            Text(item.prompt)
                .font(Typo.title(24))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if case .choice(let options, let correct) = item.kind {
                answerGrid(options, correct: correct)
            }
            if case .reveal(let chosen, let gained) = run.phase {
                reveal(chosen: chosen, gained: gained, item: item)
            }
        }
        .padding(16)
        .task(id: run.index) {
            // The time runs out: the question counts as missed.
            let index = run.index
            try? await Task.sleep(for: .seconds(GameRun.limit))
            if run.index == index, run.phase == .question { run.answer(nil) }
        }
    }

    private var timer: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: run.phase != .question)) { context in
            let left = run.phase == .question ? run.remaining(at: context.date) : 0
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: left / GameRun.limit)
                    .stroke(left < 5 ? Palette.bad : Palette.gold, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(left.rounded(.up)))").font(.system(size: 20, weight: .heavy).monospacedDigit()).foregroundStyle(.white)
            }
            .frame(width: 58, height: 58)
        }
    }

    private func answerGrid(_ options: [String], correct: Int) -> some View {
        let columns = options.count == 2 ? [GridItem(.flexible())] : [GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let tile = tiles[index % tiles.count]
                Button { run.answer(index) } label: {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: tile.icon).font(.system(size: 18, weight: .bold))
                        Text(option)
                            .font(.system(size: 16, weight: .bold))
                            .multilineTextAlignment(.leading)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white)
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: options.count == 2 ? 70 : 96, alignment: .leading)
                    .background(tile.color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .opacity(tileOpacity(index: index, correct: correct))
                    .overlay {
                        if case .reveal = run.phase, index == correct {
                            RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white, lineWidth: 4)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(run.phase != .question)
            }
        }
    }

    private func tileOpacity(index: Int, correct: Int) -> Double {
        guard case .reveal = run.phase else { return 1 }
        return index == correct ? 1 : 0.3
    }

    private func reveal(chosen: Int?, gained: Int, item: QuizItem) -> some View {
        var correct = false
        if case .choice(_, let right) = item.kind { correct = chosen == right }
        return VStack(spacing: 10) {
            HStack {
                Label(correct ? "+\(gained)" : (chosen == nil ? "Temps écoulé" : "Raté"),
                      systemImage: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(correct ? Palette.good : Palette.bad)
                Spacer()
                if !correct {
                    Text(item.correctText).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                        .multilineTextAlignment(.trailing)
                }
            }
            PrimaryButton(title: run.index + 1 == run.items.count ? "Voir le score" : "Suivante", icon: "arrow.right", color: Palette.gold) {
                withAnimation { run.next() }
                if run.phase == .end { record = store.recordGame(score: run.score) }
            }
        }
        .padding(14)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var endScreen: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: record ? "trophy.fill" : "flag.checkered")
                    .font(.system(size: 56))
                    .foregroundStyle(Palette.gold)
                    .padding(.top, 40)
                if record { Text("Nouveau record !").font(Typo.title(24)).foregroundStyle(Palette.gold) }
                Text("\(run.score)").font(.system(size: 64, weight: .heavy, design: .rounded).monospacedDigit()).foregroundStyle(.white)
                Text("points").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                HStack(spacing: 12) {
                    endStat("Bonnes réponses", "\(run.right)/\(run.items.count)")
                    endStat("Meilleure série", "\(run.bestStreak)")
                    endStat("Record", "\(store.state.gameBest)")
                }
                PrimaryButton(title: "Rejouer", icon: "arrow.counterclockwise", color: Palette.gold, action: replay)
                Button("Fermer", action: close)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                if !run.missed.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("À revoir").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                        ForEach(run.missed) { item in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.prompt).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                                Text(item.correctText).font(.system(size: 15)).foregroundStyle(Palette.gold)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .padding(22)
        }
    }

    private func endStat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 20, weight: .heavy).monospacedDigit()).foregroundStyle(.white)
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
