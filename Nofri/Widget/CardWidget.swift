import WidgetKit
import SwiftUI
import AppIntents

// « Carte du moment » : one question on the home screen. « Voir la réponse », then « Je savais » or « Pas encore »,
// right in the widget, without opening the app. A missed card comes back 20 minutes later.

struct RevealCardIntent: AppIntent {
    static let title: LocalizedStringResource = "Voir la réponse"
    static var isDiscoverable: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult {
        FlashStore.reveal()
        return .result()
    }
}

struct KnewCardIntent: AppIntent {
    static let title: LocalizedStringResource = "Je savais"
    static var isDiscoverable: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult {
        FlashStore.grade(knew: true)
        return .result()
    }
}

struct MissedCardIntent: AppIntent {
    static let title: LocalizedStringResource = "Pas encore"
    static var isDiscoverable: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult {
        FlashStore.grade(knew: false)
        return .result()
    }
}

struct CardEntry: TimelineEntry {
    let date: Date
    let card: FlashCard
    let revealed: Bool
    let due: Int
    let known: Int
}

struct CardProvider: TimelineProvider {
    private var sample: CardEntry {
        CardEntry(date: .now, card: FlashEngine.order[0], revealed: false, due: 3, known: 12)
    }

    func placeholder(in context: Context) -> CardEntry { sample }

    func getSnapshot(in context: Context, completion: @escaping (CardEntry) -> Void) {
        completion(context.isPreview ? sample : entry())
    }

    /// The card stays until it is answered; the count of cards to review is refreshed every half hour.
    func getTimeline(in context: Context, completion: @escaping (Timeline<CardEntry>) -> Void) {
        completion(Timeline(entries: [entry()], policy: .after(Date.now.addingTimeInterval(30 * 60))))
    }

    private func entry() -> CardEntry {
        let now = Date.now
        var card = FlashEngine.order[0]
        let state = FlashStore.update { card = FlashEngine.current(&$0, now: now) }
        return CardEntry(date: now, card: card, revealed: state.revealed,
                         due: FlashEngine.dueCount(state, now: now), known: FlashEngine.knownCount(state))
    }
}

struct CardWidget: Widget {
    static let kind = "nofri.cards"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: CardProvider()) { entry in
            CardWidgetView(entry: entry)
        }
        .configurationDisplayName("Carte du moment")
        .description("Une question sur l'Église, les rites et la Bible. Réponds sans ouvrir l'app : ce que tu ne sais pas revient vite.")
        .supportedFamilies([.systemMedium, .systemLarge, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

private enum CardColors {
    static let burgundy = Color(red: 0.43, green: 0.11, blue: 0.15)
    static let deep = Color(red: 0.30, green: 0.07, blue: 0.10)
    static let cream = Color(red: 0.98, green: 0.95, blue: 0.89)
    static let gold = Color(red: 0.91, green: 0.75, blue: 0.35)
    static let ink = Color(red: 0.23, green: 0.10, blue: 0.03)
}

struct CardWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CardEntry

    private var large: Bool { family == .systemLarge }

    var body: some View {
        Group {
            if family == .accessoryRectangular {
                lockScreen
            } else {
                homeScreen
            }
        }
        .widgetURL(URL(string: "nofri://cartes"))
    }

    // MARK: Lock screen: the question (or the answer once revealed), a touch opens the app.

    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.revealed ? "Réponse" : "Question")
                .font(.system(size: 11, weight: .bold))
                .widgetAccentable()
            Text(entry.revealed ? entry.card.answer : entry.card.question)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(3)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.clear, for: .widget)
    }

    // MARK: Home screen

    private var homeScreen: some View {
        VStack(alignment: .leading, spacing: large ? 10 : 6) {
            header
            if entry.revealed {
                Text(entry.card.question)
                    .font(.system(size: large ? 14 : 11.5, weight: .semibold))
                    .foregroundStyle(CardColors.cream.opacity(0.7))
                    .lineLimit(large ? 3 : 2)
                Text(entry.card.answer)
                    .font(.system(size: large ? 19 : 14.5, weight: .bold, design: .serif))
                    .foregroundStyle(CardColors.cream)
                    .minimumScaleFactor(0.7)
                    .lineLimit(large ? 6 : 4)
                if large, let more = entry.card.more {
                    Text(more)
                        .font(.system(size: 13))
                        .foregroundStyle(CardColors.cream.opacity(0.8))
                        .minimumScaleFactor(0.75)
                        .lineLimit(7)
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Button(intent: MissedCardIntent()) {
                        pill("Pas encore", icon: "arrow.counterclockwise", filled: false)
                    }
                    .buttonStyle(.plain)
                    Button(intent: KnewCardIntent()) {
                        pill("Je savais", icon: "checkmark", filled: true)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text(entry.card.question)
                    .font(.system(size: large ? 24 : 17, weight: .bold, design: .serif))
                    .foregroundStyle(CardColors.cream)
                    .minimumScaleFactor(0.65)
                    .lineLimit(large ? 6 : 4)
                Spacer(minLength: 0)
                Button(intent: RevealCardIntent()) {
                    pill("Voir la réponse", icon: "eye", filled: true)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(large ? 18 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [CardColors.burgundy, CardColors.deep], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(entry.card.categoryName.uppercased())
                .font(.system(size: 10, weight: .heavy))
                .tracking(0.6)
                .foregroundStyle(CardColors.gold)
                .lineLimit(1)
            Spacer(minLength: 4)
            if entry.due > 0 {
                Text("\(entry.due) à revoir")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CardColors.cream.opacity(0.75))
            } else {
                Text("\(entry.known) sues")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CardColors.cream.opacity(0.75))
            }
        }
    }

    private func pill(_ title: String, icon: String, filled: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold))
            Text(title).font(.system(size: 13, weight: .bold))
        }
        .foregroundStyle(filled ? CardColors.ink : CardColors.cream)
        .frame(maxWidth: .infinity)
        .padding(.vertical, large ? 11 : 8)
        .background(
            Capsule().fill(filled ? CardColors.gold : CardColors.cream.opacity(0.14))
        )
    }
}
