import SwiftUI

/// One piece of news: what the newspaper says, then « Explique-moi » (in brief, why it matters, the context,
/// the words to know, the thing to remember, a question), and the prof to ask anything about it.
struct ArticleView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let article: Article
    @State private var explaining = false
    @State private var failure: String?
    @State private var reading: URL?
    @State private var picked: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 6) {
                    Text(article.source).font(.system(size: 13, weight: .bold)).foregroundStyle(Tint.accent)
                    Text("·").foregroundStyle(Tint.muted)
                    Text(article.date.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute()))
                        .font(.system(size: 13)).foregroundStyle(Tint.muted)
                    Text("(\(article.date.ago))").font(.system(size: 13)).foregroundStyle(Tint.muted)
                }
                Text(article.title)
                    .font(.system(size: 24, weight: .heavy))
                    .foregroundStyle(Tint.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let image = article.image {
                    AsyncImage(url: image) { phase in
                        if let picture = phase.image { picture.resizable().scaledToFill() } else { Tint.card }
                    }
                    .frame(height: 190)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                if !article.summary.isEmpty {
                    Text(article.summary)
                        .font(.system(size: 16))
                        .foregroundStyle(Tint.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button { reading = article.link } label: {
                    Label("Lire l'article en entier", systemImage: "book")
                        .font(.system(size: 16, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Tint.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                Text("Il s'ouvre ici, en mode lecture, sur le site de \(article.source). Les articles réservés aux abonnés restent coupés.")
                    .font(.system(size: 12))
                    .foregroundStyle(Tint.muted)

                Divider().overlay(Tint.line)

                if let explanation = store.explanation(for: article) {
                    explained(explanation)
                } else {
                    explainButton
                }
                if let failure {
                    Text(failure).font(.system(size: 14)).foregroundStyle(Tint.down)
                }

                NavigationLink {
                    TeacherView(article: article)
                } label: {
                    Label("Poser une question au prof sur ce sujet", systemImage: "graduationcap")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Tint.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(.top, 4)
            }
            .padding(18)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: article.link) { Image(systemName: "square.and.arrow.up") }
            }
        }
        .sheet(item: $reading) { SafariView(url: $0).ignoresSafeArea() }
    }

    private var explainButton: some View {
        Button {
            explaining = true
            failure = nil
            Task {
                do { _ = try await store.explain(article) } catch { failure = error.localizedDescription }
                explaining = false
            }
        } label: {
            HStack(spacing: 10) {
                if explaining { ProgressView().tint(.white) }
                Text(explaining ? "Le prof explique…" : "Explique-moi simplement")
                    .font(.system(size: 16, weight: .bold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Tint.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(explaining)
    }

    @ViewBuilder private func explained(_ e: Explanation) -> some View {
        block("En bref", e.enBref, icon: "text.alignleft")
        block("Pourquoi c'est important", e.pourquoi, icon: "exclamationmark.circle")
        block("Le contexte", e.contexte, icon: "clock.arrow.circlepath")
        if !e.mots.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label("Les mots à connaître", systemImage: "character.book.closed")
                    .font(.system(size: 15, weight: .bold)).foregroundStyle(Tint.accent)
                ForEach(e.mots) { term in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(term.mot).font(.system(size: 15, weight: .bold)).foregroundStyle(Tint.ink)
                        Text(term.definition).font(.system(size: 15)).foregroundStyle(Tint.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("Ajoutés à « Mes mots », dans l'onglet du prof.")
                    .font(.system(size: 12)).foregroundStyle(Tint.muted)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tint.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("À RETENIR").font(.system(size: 11, weight: .heavy)).tracking(1.2).foregroundStyle(.white.opacity(0.8))
            Text(e.aRetenir).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tint.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        if let quiz = e.quiz { quizView(quiz) }
        Text("Expliqué par Claude à partir du titre et du résumé de l'article : pour le détail, lis l'article.")
            .font(.system(size: 12)).foregroundStyle(Tint.muted)
    }

    private func block(_ title: String, _ text: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(Tint.accent)
            Written(text: text)
        }
    }

    private func quizView(_ quiz: Quiz) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("As-tu compris ?", systemImage: "questionmark.bubble").font(.system(size: 15, weight: .bold))
                .foregroundStyle(Tint.accent)
            Text(quiz.question).font(.system(size: 16, weight: .semibold)).foregroundStyle(Tint.ink)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(quiz.choix.enumerated()), id: \.offset) { index, choice in
                Button { withAnimation { picked = index } } label: {
                    HStack {
                        Text(choice).font(.system(size: 15)).multilineTextAlignment(.leading)
                        Spacer()
                        if picked != nil, index == quiz.bonne {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Tint.up)
                        } else if picked == index {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Tint.down)
                        }
                    }
                    .foregroundStyle(Tint.ink)
                    .padding(12)
                    .background(background(index, quiz), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(picked != nil)
            }
            if let picked {
                Text((picked == quiz.bonne ? "Bravo ! " : "Pas tout à fait. ") + quiz.explication)
                    .font(.system(size: 14)).foregroundStyle(Tint.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Tint.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func background(_ index: Int, _ quiz: Quiz) -> Color {
        guard let picked else { return .white }
        if index == quiz.bonne { return Tint.up.opacity(0.15) }
        return index == picked ? Tint.down.opacity(0.12) : .white
    }
}
