import SwiftUI

/// « Parcours » : the Bible in the order of time, one lesson after another.
struct PathView: View {
    @Environment(Store.self) private var store
    @Binding var session: Session?
    @State private var settings = false
    private let library = Library.shared

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    nextCard
                    if store.dueCount > 0 { reviewCard }
                    ForEach(library.erasWithLessons) { era in
                        eraSection(era).id(era.id)
                    }
                    comingSoon
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .screenBackground()
            .onAppear {
                if case .lesson(let id) = store.nextStep, let lesson = library.lesson(id), library.position(id) > 2 {
                    proxy.scrollTo(lesson.era, anchor: .top)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $settings) { SettingsView() }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Graphi").font(Typo.title(32)).foregroundStyle(Palette.ink)
                Text("\(store.passedCount) leçons sur \(library.lessons.count) · Ancien Testament")
                    .font(Typo.caption).foregroundStyle(Palette.muted)
            }
            Spacer()
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                Text("\(store.streak)").monospacedDigit()
            }
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(store.doneToday ? Palette.gold : Palette.muted)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Palette.card, in: Capsule())
            .accessibilityLabel("Série : \(store.streak) jours")
            Button { settings = true } label: {
                Image(systemName: "gearshape").font(.system(size: 18, weight: .semibold))
                    .frame(width: 40, height: 40)
            }
            .foregroundStyle(Palette.ink)
            .accessibilityLabel("Réglages")
        }
        .padding(.top, 12)
    }

    @ViewBuilder private var nextCard: some View {
        switch store.nextStep {
        case .lesson(let id):
            if let lesson = library.lesson(id), let era = library.era(lesson.era) {
                bigCard(color: Palette.era(era.number),
                        kicker: "Époque \(era.number) · \(era.shortTitle)",
                        title: lesson.title,
                        detail: "\(lesson.ref) · \(lesson.date)",
                        button: store.best(id) == nil ? "Commencer" : "Reprendre") {
                    session = .lesson(id)
                }
            }
        case .exam(let id):
            if let era = library.era(id) {
                bigCard(color: Palette.era(era.number),
                        kicker: "Toutes les leçons de l'époque sont faites",
                        title: "Contrôle : \(era.title)",
                        detail: "Il faut \(Store.examThreshold) % pour ouvrir l'époque suivante.",
                        button: "Passer le contrôle") {
                    session = .exam(id)
                }
            }
        case .done:
            Panel {
                Text("Tu as fini tout l'Ancien Testament.").font(Typo.title(22)).foregroundStyle(Palette.ink)
                Text("Le Nouveau Testament arrive. En attendant, révise et joue pour garder tout en tête.")
                    .font(Typo.body(16)).foregroundStyle(Palette.muted)
            }
        }
    }

    private func bigCard(color: Color, kicker: String, title: String, detail: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kicker.uppercased()).font(.system(size: 11, weight: .bold)).tracking(1).opacity(0.85)
            Text(title).font(Typo.title(28)).fixedSize(horizontal: false, vertical: true)
            Text(detail).font(.system(size: 14, weight: .medium)).opacity(0.9)
            Button(action: action) {
                Text(button)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(color)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [color, color.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
    }

    private var reviewCard: some View {
        Button { session = .review } label: {
            HStack(spacing: 14) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Palette.gold)
                    .frame(width: 44, height: 44)
                    .background(Palette.gold.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Révisions du jour").font(.system(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
                    Text("\(min(store.dueCount, 12)) questions de ce que tu as déjà appris")
                        .font(Typo.caption).foregroundStyle(Palette.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Palette.muted)
            }
            .padding(16)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.gold.opacity(0.5), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private func eraSection(_ era: Era) -> some View {
        let lessons = library.lessons(in: era.id)
        let done = lessons.filter { store.isPassed($0.id) }.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(era.number)")
                    .font(Typo.title(15))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Palette.era(era.number), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(era.title).font(Typo.title(20)).foregroundStyle(Palette.ink)
                    Text(era.dates).font(Typo.caption).foregroundStyle(Palette.muted)
                }
                Spacer()
                Text("\(done)/\(lessons.count)").font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Palette.muted)
            }
            .padding(.bottom, 10)
            VStack(spacing: 0) {
                ForEach(lessons) { lesson in
                    lessonRow(lesson)
                    Divider().padding(.leading, 56)
                }
                examRow(era)
            }
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.line, lineWidth: 1))
        }
    }

    private func lessonRow(_ lesson: Lesson) -> some View {
        let unlocked = store.isUnlocked(lesson)
        let passed = store.isPassed(lesson.id)
        return Button {
            if unlocked { session = .lesson(lesson.id) }
        } label: {
            HStack(spacing: 14) {
                ScoreBadge(score: store.best(lesson.id), passed: passed, locked: !unlocked)
                VStack(alignment: .leading, spacing: 2) {
                    Text(lesson.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(unlocked ? Palette.ink : Palette.muted)
                    Text(lesson.ref).font(.system(size: 12.5)).foregroundStyle(Palette.muted).lineLimit(1)
                }
                Spacer()
                if let best = store.best(lesson.id) {
                    Text("\(best) %")
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundStyle(passed ? Palette.good : Palette.bad)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!unlocked)
    }

    private func examRow(_ era: Era) -> some View {
        let unlocked = store.isExamUnlocked(era.id)
        let passed = store.isEraPassed(era.id)
        return Button {
            if unlocked { session = .exam(era.id) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: passed ? "rosette" : (unlocked ? "flag.checkered" : "lock.fill"))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(passed ? Palette.gold : (unlocked ? Palette.accent : Palette.muted.opacity(0.6)))
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Contrôle de l'époque").font(.system(size: 16, weight: .bold))
                        .foregroundStyle(unlocked ? Palette.ink : Palette.muted)
                    Text("\(Store.examThreshold) % pour passer à la suite").font(.system(size: 12.5)).foregroundStyle(Palette.muted)
                }
                Spacer()
                if let best = store.state.examBest[era.id] {
                    Text("\(best) %")
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundStyle(passed ? Palette.good : Palette.bad)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Palette.gold.opacity(passed ? 0.1 : 0.04))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!unlocked)
    }

    private var comingSoon: some View {
        Panel {
            SectionLabel("Bientôt")
            Text("Jésus, l'Église, l'Apocalypse")
                .font(Typo.title(20)).foregroundStyle(Palette.ink)
            Text("Le Nouveau Testament arrive dans le parcours. Ses 27 livres ont déjà leur fiche dans l'onglet Livres, et ses dates sont sur la frise.")
                .font(Typo.body(15)).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
