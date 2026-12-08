import SwiftUI

/// What opens full screen from the path.
enum Session: Identifiable, Hashable {
    case lesson(String)
    case exam(String)
    case review

    var id: String {
        switch self {
        case .lesson(let id): "lesson-\(id)"
        case .exam(let id): "exam-\(id)"
        case .review: "review"
        }
    }
}

struct SessionView: View {
    let session: Session

    var body: some View {
        switch session {
        case .lesson(let id):
            if let lesson = Library.shared.lesson(id) { LessonFlow(lesson: lesson) }
        case .exam(let id):
            if let era = Library.shared.era(id) { ExamFlow(era: era) }
        case .review:
            ReviewFlow()
        }
    }
}

// MARK: - Lesson: the story, then the questions

struct LessonFlow: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let lesson: Lesson

    private enum Phase {
        case story
        case quiz(QuizRun)
        case result(score: Int, passed: Bool, missed: [QuizItem])
    }

    @State private var phase = Phase.story

    var body: some View {
        switch phase {
        case .story:
            StoryView(lesson: lesson, onClose: { dismiss() }, onReady: startQuiz)
        case .quiz(let run):
            QuizView(run: run, title: lesson.title, onClose: { dismiss() }) { finish(run) }
        case .result(let score, let passed, let missed):
            ResultView(title: lesson.title, score: score, needed: store.threshold, passed: passed, missed: missed,
                       passText: "Leçon validée. Ses questions reviendront dans tes révisions.",
                       failText: "Il faut \(store.threshold) % du premier coup. Relis l'histoire ou refais les questions : c'est en recommençant que ça rentre.",
                       onRetry: startQuiz, onReread: { phase = .story }, onClose: { dismiss() })
        }
    }

    private func startQuiz() {
        let items = QuizBuilder.lesson(lesson, store: store)
        phase = .quiz(QuizRun(items: items) { item, correct in
            if item.reviewable { Store.shared.recordReview(item.id, correct: correct) }
        })
    }

    private func finish(_ run: QuizRun) {
        let passed = store.recordLesson(lesson.id, score: run.score, missed: run.missed, questions: lesson.questions.map(\.id))
        Reminders.reschedule()
        phase = .result(score: run.score, passed: passed, missed: run.missedItems)
    }
}

/// The story in a few cards, like stories on Instagram: touch the right to go on, the left to go back.
struct StoryView: View {
    let lesson: Lesson
    let onClose: () -> Void
    let onReady: () -> Void
    @AppStorage("graphi.textSize") private var textSize = 19.0
    @State private var page = 0
    @State private var reading = false

    private var era: Era? { Library.shared.era(lesson.era) }
    private var pageCount: Int { lesson.cards.count + 1 }
    private var color: Color { Palette.era(era?.number ?? 1) }

    var body: some View {
        ZStack {
            LinearGradient(colors: [color, color.opacity(0.75), Palette.ink.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                bars
                header
                GeometryReader { geo in
                    ScrollView {
                        pageContent
                            .padding(.horizontal, 24)
                            .padding(.vertical, 20)
                            .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
                    }
                    .scrollIndicators(.hidden)
                    .contentShape(Rectangle())
                    // The left third goes back, the rest goes on.
                    .onTapGesture { point in
                        if point.x < geo.size.width / 3 { back() } else { forward() }
                    }
                }
                footer
            }
        }
        .sheet(isPresented: $reading) {
            NavigationStack { ReaderView(lesson: lesson) }
        }
    }

    private var bars: some View {
        HStack(spacing: 4) {
            ForEach(0..<pageCount, id: \.self) { i in
                Capsule()
                    .fill(.white.opacity(i <= page ? 0.95 : 0.3))
                    .frame(height: 3)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(lesson.title)
                    .font(.system(size: 15, weight: .bold))
                Text([era?.shortTitle, lesson.ref].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12))
                    .opacity(0.85)
            }
            Spacer()
            TextSizeButtons(size: $textSize, color: .white)
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Fermer")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    @ViewBuilder private var pageContent: some View {
        if page < lesson.cards.count {
            let card = lesson.cards[page]
            VStack(alignment: .leading, spacing: 16) {
                if page == 0 {
                    Label(lesson.date, systemImage: "hourglass")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.white.opacity(0.18), in: Capsule())
                }
                Text(card.title)
                    .font(Typo.title(textSize + 9))
                Text(card.text)
                    .font(Typo.body(textSize + 2))
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
        } else {
            VStack(alignment: .leading, spacing: 18) {
                Text("À retenir")
                    .font(Typo.title(textSize + 9))
                    .foregroundStyle(.white)
                Text(lesson.retenir)
                    .font(Typo.body(textSize + 2))
                    .lineSpacing(5)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    if let previous = Library.shared.previous(lesson) {
                        Label("Avant : \(previous.title)", systemImage: "arrow.up")
                    }
                    if let next = Library.shared.next(lesson) {
                        Label("Après : \(next.title)", systemImage: "arrow.down")
                    }
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if page == pageCount - 1 {
                PrimaryButton(title: "Passer aux questions", icon: "checkmark.circle", color: Palette.gold, action: onReady)
                Button { reading = true } label: {
                    Label("Lire en détail", systemImage: "book")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.vertical, 8)
                }
            } else {
                Text("Touche l'écran pour continuer")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.vertical, 14)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private func forward() {
        guard page < pageCount - 1 else { return }
        withAnimation(.easeOut(duration: 0.2)) { page += 1 }
    }

    private func back() {
        guard page > 0 else { return }
        withAnimation(.easeOut(duration: 0.2)) { page -= 1 }
    }
}

// MARK: - Era test

struct ExamFlow: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let era: Era

    private enum Phase {
        case intro
        case quiz(QuizRun)
        case result(score: Int, passed: Bool, missed: [QuizItem])
    }

    @State private var phase = Phase.intro

    var body: some View {
        switch phase {
        case .intro:
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)) }
                        .foregroundStyle(Palette.ink)
                        .accessibilityLabel("Fermer")
                }
                Spacer()
                SectionLabel("Contrôle de l'époque \(era.number)")
                Text(era.title).font(Typo.title(32)).foregroundStyle(Palette.ink)
                Text(era.dates).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.era(era.number))
                Text("Des questions sur toutes les leçons de l'époque, sur ses livres et sur l'ordre des événements. Il faut \(Store.examThreshold) % du premier coup pour ouvrir l'époque suivante.")
                    .font(Typo.body(17)).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let best = store.state.examBest[era.id] {
                    Text("Ton meilleur score : \(best) %").font(Typo.caption).foregroundStyle(Palette.muted)
                }
                Spacer()
                PrimaryButton(title: "Commencer", icon: "flag.checkered", action: start)
            }
            .padding(24)
            .screenBackground()
        case .quiz(let run):
            QuizView(run: run, title: "Contrôle : \(era.shortTitle)", onClose: { dismiss() }) { finish(run) }
        case .result(let score, let passed, let missed):
            ResultView(title: "Contrôle : \(era.title)", score: score, needed: Store.examThreshold, passed: passed, missed: missed,
                       passText: "Époque validée. La suite du parcours est ouverte.",
                       failText: "Il faut \(Store.examThreshold) %. Revois les leçons de l'époque, puis recommence : les questions changent à chaque fois.",
                       onRetry: start, onReread: nil, onClose: { dismiss() })
        }
    }

    private func start() {
        phase = .quiz(QuizRun(items: QuizBuilder.exam(era.id, store: store)) { item, correct in
            if item.reviewable { Store.shared.recordReview(item.id, correct: correct) }
        })
    }

    private func finish(_ run: QuizRun) {
        let passed = store.recordExam(era.id, score: run.score)
        Reminders.reschedule()
        phase = .result(score: run.score, passed: passed, missed: run.missedItems)
    }
}

// MARK: - Review

struct ReviewFlow: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var run: QuizRun?
    @State private var done = false

    var body: some View {
        Group {
            if done, let run {
                ResultView(title: "Révisions", score: run.score, needed: nil, passed: true, missed: run.missedItems,
                           passText: "\(run.rightCount) sur \(run.countingTotal) du premier coup. Ce que tu as raté reviendra demain ; le reste, plus tard.",
                           failText: "", onRetry: nil, onReread: nil, onClose: { dismiss() })
            } else if let run {
                QuizView(run: run, title: "Révisions", onClose: { dismiss() }) {
                    store.finishReview()
                    Reminders.reschedule()
                    done = true
                }
            } else {
                Color.clear
            }
        }
        .onAppear {
            guard run == nil else { return }
            run = QuizRun(items: QuizBuilder.review(store.dueReviews())) { item, correct in
                Store.shared.recordReview(item.id, correct: correct)
            }
        }
    }
}

// MARK: - Questions

struct QuizView: View {
    let run: QuizRun
    let title: String
    let onClose: () -> Void
    let onFinish: () -> Void
    @State private var placed: [String] = []
    @State private var confirmClose = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let item = run.current {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !item.counts, let lesson = item.lessonID.flatMap({ Library.shared.lesson($0) }) {
                            Label("Rappel : \(lesson.title)", systemImage: "arrow.counterclockwise")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Palette.gold)
                        }
                        Text(item.prompt)
                            .font(Typo.title(23))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        switch item.kind {
                        case .choice(let options, let correct):
                            choices(options, correct: correct)
                        case .order(let items, let shuffled):
                            ordering(items: items, shuffled: shuffled)
                        }
                    }
                    .padding(22)
                }
                .id("\(run.position)")
                if let feedback = run.feedback {
                    feedbackPanel(item, feedback: feedback)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if case .order(let items, _) = item.kind {
                    orderBar(items)
                }
            }
        }
        .screenBackground()
        // A new question always starts with nothing placed (also when a missed one comes back).
        .onChange(of: run.position) { _, _ in placed = [] }
        .animation(.easeOut(duration: 0.2), value: run.feedback == nil)
        .confirmationDialog("Arrêter ?", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Arrêter", role: .destructive, action: onClose)
            Button("Continuer", role: .cancel) {}
        } message: {
            Text("Ce que tu as fait dans cette séance ne sera pas compté.")
        }
        .onChange(of: run.finished) { _, finished in
            if finished { onFinish() }
        }
        .onAppear { if run.finished { onFinish() } }
    }

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack {
                Button { confirmClose = true } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 36)
                }
                .foregroundStyle(Palette.ink)
                .accessibilityLabel("Arrêter")
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                Spacer()
                Text("\(run.solved.count) / \(run.uniqueIDs.count)")
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Palette.muted)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.line)
                    Capsule().fill(Palette.accent).frame(width: geo.size.width * run.progress)
                }
            }
            .frame(height: 6)
            .animation(.easeOut, value: run.progress)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func choices(_ options: [String], correct: Int) -> some View {
        VStack(spacing: 10) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                Button { run.choose(index) } label: {
                    HStack {
                        Text(option)
                            .font(.system(size: 17, weight: .medium))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if let feedback = run.feedback {
                            if index == correct {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.good)
                            } else if feedback.chosen == index {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.bad)
                            }
                        }
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(background(index: index, correct: correct), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(border(index: index, correct: correct), lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .disabled(run.feedback != nil)
            }
        }
    }

    private func background(index: Int, correct: Int) -> Color {
        guard let feedback = run.feedback else { return Palette.card }
        if index == correct { return Palette.good.opacity(0.14) }
        if feedback.chosen == index { return Palette.bad.opacity(0.12) }
        return Palette.card
    }

    private func border(index: Int, correct: Int) -> Color {
        guard let feedback = run.feedback else { return Palette.line }
        if index == correct { return Palette.good }
        if feedback.chosen == index { return Palette.bad }
        return Palette.line
    }

    private func ordering(items: [String], shuffled: [String]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Touche les éléments du premier au dernier. Touche un élément placé pour le retirer.")
                .font(Typo.caption).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                ForEach(Array(placed.enumerated()), id: \.offset) { index, text in
                    Button {
                        if run.feedback == nil, placed.indices.contains(index) { placed.remove(at: index) }
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(orderColor(index: index, items: items), in: Circle())
                            Text(text).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.ink)
                                .multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(12)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Palette.line))
                    }
                    .buttonStyle(.plain)
                }
            }
            let remaining = shuffled.filter { !placed.contains($0) }
            if !remaining.isEmpty && run.feedback == nil {
                FlowLayout(spacing: 8) {
                    ForEach(remaining, id: \.self) { text in
                        Button {
                            if !placed.contains(text) { placed.append(text) }
                        } label: {
                            Text(text)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Palette.accent)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(Palette.accent.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// Fixed at the bottom of the screen, so it is always there: « Valider » once everything is placed.
    private func orderBar(_ items: [String]) -> some View {
        let left = items.count - placed.filter { items.contains($0) }.count
        return HStack(spacing: 10) {
            if !placed.isEmpty {
                Button { placed = [] } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Palette.accent)
                        .frame(width: 54, height: 54)
                        .background(Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tout retirer")
            }
            PrimaryButton(title: left == 0 ? "Valider" : "Encore \(left) à placer",
                          icon: left == 0 ? "checkmark" : nil,
                          color: left == 0 ? Palette.accent : Palette.muted.opacity(0.45)) {
                if left == 0 { run.submitOrder(placed.filter { items.contains($0) }) }
            }
            .disabled(left != 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Palette.background.ignoresSafeArea(edges: .bottom))
    }

    private func orderColor(index: Int, items: [String]) -> Color {
        guard run.feedback != nil else { return Palette.accent }
        return index < items.count && placed[index] == items[index] ? Palette.good : Palette.bad
    }

    private func feedbackPanel(_ item: QuizItem, feedback: QuizRun.Feedback) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(feedback.correct ? "Juste !" : "Pas tout à fait",
                  systemImage: feedback.correct ? "checkmark.circle.fill" : "arrow.uturn.backward.circle.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(feedback.correct ? Palette.good : Palette.bad)
            if !feedback.correct {
                Text("La bonne réponse : \(item.correctText)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let lesson = item.lessonID.flatMap({ Library.shared.lesson($0) }) {
                    Text(lesson.retenir)
                        .font(Typo.body(15))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Cette question va revenir un peu plus loin.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.muted)
            }
            PrimaryButton(title: "Continuer", color: feedback.correct ? Palette.good : Palette.accent) {
                withAnimation { run.next() }
            }
        }
        .padding(20)
        .background(
            (feedback.correct ? Palette.good : Palette.bad).opacity(0.08)
                .background(Palette.background)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

// MARK: - Result

struct ResultView: View {
    let title: String
    let score: Int
    let needed: Int?
    let passed: Bool
    let missed: [QuizItem]
    let passText: String
    let failText: String
    let onRetry: (() -> Void)?
    let onReread: (() -> Void)?
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    Circle().stroke(Palette.line, lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: CGFloat(score) / 100)
                        .stroke(passed ? Palette.good : Palette.bad, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text("\(score) %").font(Typo.title(38)).foregroundStyle(Palette.ink)
                        if let needed { Text("il faut \(needed) %").font(Typo.caption).foregroundStyle(Palette.muted) }
                    }
                }
                .frame(width: 170, height: 170)
                .padding(.top, 30)
                Text(passed ? (needed == nil ? "Bravo" : "Validé") : "Pas encore")
                    .font(Typo.title(28))
                    .foregroundStyle(passed ? Palette.good : Palette.bad)
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.muted)
                Text(passed ? passText : failText)
                    .font(Typo.body(17))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    if !passed, let onRetry { PrimaryButton(title: "Refaire les questions", icon: "arrow.counterclockwise", action: onRetry) }
                    if !passed, let onReread { SecondaryButton(title: "Relire l'histoire", icon: "book", action: onReread) }
                    if passed { PrimaryButton(title: "Continuer", icon: "arrow.right", action: onClose) }
                    else { SecondaryButton(title: "Plus tard", action: onClose) }
                }
                if !missed.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Ratées du premier coup")
                        ForEach(missed) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.prompt).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text(item.correctText).font(.system(size: 15)).foregroundStyle(Palette.good)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(24)
        }
        .screenBackground()
    }
}

/// Lays out views in rows, wrapping like words.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
