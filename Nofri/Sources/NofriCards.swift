import SwiftUI
import WidgetKit

/// The « carte du moment » on the home screen: the same card as the widget, answered here or there.
struct NofriCardOfTheMoment: View {
    /// « Tout voir » opens the list of all the cards (hidden inside that list).
    var onOpenAll: (() -> Void)?
    /// Called after an answer, so that the screen around can refresh its numbers.
    var onAnswer: (() -> Void)?
    @Environment(\.scenePhase) private var scenePhase
    @State private var state = FlashState.load()

    private var card: FlashCard { FlashEngine.card(state.currentID) ?? FlashEngine.order[0] }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("CARTE DU MOMENT · \(card.categoryName.uppercased())")
                    .font(Theme.Font.caption(.bold))
                    .tracking(0.6)
                    .foregroundStyle(Theme.gold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if let onOpenAll {
                    Button(action: onOpenAll) {
                        Text("Tout voir")
                            .font(Theme.Font.caption(.bold))
                            .foregroundStyle(Theme.onBurgundy)
                    }
                    .buttonStyle(.press)
                }
            }
            Text(card.question)
                .font(Theme.Font.jakarta(19, .bold, relativeTo: .title3))
                .foregroundStyle(Theme.onBurgundy)
                .fixedSize(horizontal: false, vertical: true)
            if state.revealed {
                Text(card.answer)
                    .font(Theme.Font.callout)
                    .foregroundStyle(Theme.onBurgundy)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.onBurgundy.opacity(0.1)))
                if let more = card.more {
                    Text(more)
                        .font(Theme.Font.caption(.medium))
                        .foregroundStyle(Theme.onBurgundy.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Theme.Spacing.s) {
                    button("Pas encore", filled: false) { act { FlashEngine.grade(&$0, knew: false, now: .now) } }
                    button("Je savais", filled: true) { act { FlashEngine.grade(&$0, knew: true, now: .now) } }
                }
            } else {
                button("Voir la réponse", filled: true) { act { FlashEngine.reveal(&$0, now: .now) } }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous).fill(Theme.burgundy))
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reload() }
        }
        .animation(.easeOut(duration: 0.2), value: state.revealed)
        .animation(.easeOut(duration: 0.2), value: state.currentID)
    }

    private func button(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Font.jakarta(15, .bold, relativeTo: .headline))
                .foregroundStyle(filled ? Theme.onGold : Theme.onBurgundy)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(filled ? Theme.gold : Theme.onBurgundy.opacity(0.14)))
        }
        .buttonStyle(.press)
    }

    /// Change the shared state, then refresh the widget.
    private func act(_ change: (inout FlashState) -> Void) {
        state = FlashStore.update(change)
        WidgetCenter.shared.reloadTimelines(ofKind: "nofri.cards")
        onAnswer?()
    }

    private func reload() {
        state = FlashStore.update { FlashEngine.current(&$0, now: .now) }
    }
}

/// All the cards: where you stand, how to put the widget on the home screen, and every question to read.
struct NofriCardsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var state = FlashState.load()
    @State private var opened: Set<String> = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                    numbers
                    NofriCardOfTheMoment(onAnswer: { state = FlashState.load() })
                    howTo
                    ForEach(FlashDeck.categories.indices, id: \.self) { category in
                        categoryBlock(category)
                    }
                }
                .padding(.horizontal, Theme.Spacing.page)
                .padding(.vertical, Theme.Spacing.m)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Les cartes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                        .font(Theme.Font.jakarta(16, .semibold))
                        .foregroundStyle(Theme.ink)
                }
            }
            .onAppear { state = FlashState.load() }
        }
    }

    private var numbers: some View {
        let total = FlashDeck.cards.count
        return HStack(spacing: Theme.Spacing.s) {
            tile("Vues", "\(FlashEngine.seenCount(state)) / \(total)")
            tile("Sues", "\(FlashEngine.knownCount(state))")
            tile("À revoir", "\(FlashEngine.dueCount(state, now: .now))")
        }
    }

    private func tile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(Theme.Font.caption(.bold))
                .tracking(0.6)
                .foregroundStyle(Theme.secondaryText)
            Text(value)
                .font(Theme.Font.jakarta(20, .bold, relativeTo: .title3))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var howTo: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("METS-LA SUR TON ÉCRAN D'ACCUEIL")
                .font(Theme.Font.caption(.bold))
                .tracking(0.6)
                .foregroundStyle(Theme.secondaryText)
            step(1, "Reste appuyé sur un espace vide de ton écran d'accueil, jusqu'à ce que les icônes bougent.")
            step(2, "Touche « Modifier » en haut à gauche, puis « Ajouter un widget ».")
            step(3, "Cherche « Nofri », choisis « Carte du moment », en taille moyenne ou grande.")
            step(4, "Réponds directement dans le widget : « Voir la réponse », puis « Je savais » ou « Pas encore ».")
            Text("Ce que tu ne sais pas revient 20 minutes plus tard, puis de plus en plus espacé quand tu le sais. Dix nouvelles cartes par jour, pas plus. Tu peux aussi la mettre sur l'écran verrouillé.")
                .font(Theme.Font.caption(.medium))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(Theme.Font.caption(.bold))
                .foregroundStyle(Theme.onBurgundy)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Theme.burgundy))
            Text(text)
                .font(Theme.Font.callout)
                .foregroundStyle(Theme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func categoryBlock(_ category: Int) -> some View {
        let cards = FlashDeck.cards.filter { $0.category == category }
        let known = cards.filter { FlashEngine.isKnown($0.id, in: state) }.count
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(FlashDeck.categories[category])
                    .font(Theme.Font.jakarta(18, .bold, relativeTo: .headline))
                    .foregroundStyle(Theme.primaryText)
                Spacer()
                Text("\(known) / \(cards.count) sues")
                    .font(Theme.Font.caption(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            ForEach(cards) { card in
                Button {
                    if opened.contains(card.id) { opened.remove(card.id) } else { opened.insert(card.id) }
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: FlashEngine.isKnown(card.id, in: state) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(FlashEngine.isKnown(card.id, in: state) ? Theme.success : Theme.inactive)
                            Text(card.question)
                                .font(Theme.Font.jakarta(15, .semibold, relativeTo: .body))
                                .foregroundStyle(Theme.primaryText)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        if opened.contains(card.id) {
                            Text(card.answer)
                                .font(Theme.Font.callout)
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            if let more = card.more {
                                Text(more)
                                    .font(Theme.Font.caption(.medium))
                                    .foregroundStyle(Theme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(opened.contains(card.id) ? "Cache la réponse" : "Montre la réponse")
                if card.id != cards.last?.id { Divider() }
            }
        }
        .card()
    }
}
