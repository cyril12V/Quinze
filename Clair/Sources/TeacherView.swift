import SwiftUI

/// « Le prof » : ask anything about the news, the economy, politics or a company, and get an answer
/// written live, with the sources it found on the web.
struct TeacherView: View {
    @Environment(Store.self) private var store
    /// The article being read, when the prof is opened from one.
    var article: Article?
    /// A first question asked at once (from a suggestion).
    var start: String?

    @State private var messages: [ChatMessage] = []
    @State private var draft = ""
    @State private var answering = false
    @State private var failure: String?
    @State private var started = false
    @State private var reading: URL?
    @AppStorage("prof.web") private var webSearch = true
    @FocusState private var focused: Bool

    init(article: Article? = nil, start: String? = nil) {
        self.article = article
        self.start = start
    }

    private var suggestions: [String] {
        if article != nil {
            return ["Explique-moi ce sujet comme si j'avais 15 ans", "Qui sont les acteurs, et que veulent-ils ?",
                    "Qu'est-ce que ça change pour moi ?", "Que s'est-il passé avant ?"]
        }
        return ["C'est quoi l'inflation ?", "Comment marche la Bourse ?", "Que font Anthropic et OpenAI ?",
                "Qui gouverne la France aujourd'hui ?", "Pourquoi le prix du pétrole bouge ?", "C'est quoi la dette publique ?"]
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if messages.isEmpty { welcome }
                        ForEach(messages) { message in
                            bubble(message).id(message.id)
                        }
                        if let failure {
                            Text(failure).font(.system(size: 14)).foregroundStyle(Tint.down)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.last?.text) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            }
            inputBar
        }
        .navigationTitle(article == nil ? "Le prof" : "Question au prof")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if article == nil && start == nil {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { WordsView() } label: { Label("Mes mots", systemImage: "character.book.closed") }
                }
                ToolbarItem(placement: .topBarTrailing) { SettingsButton() }
            }
            if !messages.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { messages = []; failure = nil } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("Nouvelle conversation")
                        .disabled(answering)
                }
            }
        }
        .sheet(item: $reading) { SafariView(url: $0, reader: false).ignoresSafeArea() }
        .onAppear {
            guard !started else { return }
            started = true
            if let start { send(start) }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let article {
                Text("Tu lis : « \(article.title) »").font(.system(size: 14, weight: .semibold)).foregroundStyle(Tint.muted)
            } else {
                Text("Pose-moi n'importe quelle question sur l'actu, l'économie, la politique ou une entreprise. Je réponds simplement, et je cherche les infos récentes sur le web.")
                    .font(.system(size: 15)).foregroundStyle(Tint.ink)
            }
            if !store.hasKey {
                Text("Pour que le prof réponde, ajoute ta clé Claude dans les réglages (roue dentée).")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Tint.down)
            }
            ForEach(suggestions, id: \.self) { q in
                Button { send(q) } label: {
                    Text(q).font(.system(size: 14, weight: .semibold)).foregroundStyle(Tint.accent)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Tint.soft, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private func bubble(_ message: ChatMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(Tint.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let searching = message.searching, message.text.isEmpty || answering && message.id == messages.last?.id {
                    Label(searching.isEmpty ? "Le prof cherche sur le web…" : "Recherche : \(searching)", systemImage: "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Tint.muted)
                }
                if message.text.isEmpty {
                    ProgressView()
                } else {
                    Written(text: message.text, size: 15)
                }
                if !message.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sources").font(.system(size: 12, weight: .bold)).foregroundStyle(Tint.muted)
                        ForEach(message.sources) { source in
                            Button { reading = source.url } label: {
                                Label(source.title, systemImage: "link").font(.system(size: 12)).lineLimit(1)
                            }
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tint.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField("Ta question…", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($focused)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Tint.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .submitLabel(.send)
                .onSubmit { send(draft) }
            Button { send(draft) } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 32))
            }
            .disabled(answering || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var context: String? {
        guard let article else { return nil }
        var text = "« \(article.title) » (\(article.source), \(article.date.ago))"
        if !article.summary.isEmpty { text += "\nRésumé : \(article.summary)" }
        if let e = store.explanation(for: article) { text += "\nCe que tu lui as déjà expliqué : \(e.enBref) \(e.pourquoi)" }
        return text
    }

    private func send(_ raw: String) {
        let question = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !answering else { return }
        draft = ""
        failure = nil
        guard let ai = AI() else {
            failure = AI.Failure.noKey.errorDescription
            return
        }
        messages.append(ChatMessage(role: .user, text: question))
        messages.append(ChatMessage(role: .assistant, text: ""))
        let index = messages.count - 1
        answering = true
        let history = Array(messages.dropLast())
        let stream = ai.teach(history, context: context, webSearch: webSearch)
        Task {
            do {
                for try await event in stream {
                    switch event {
                    case .text(let piece): messages[index].text += piece
                    case .searching(let query):
                        if messages[index].searching == nil || !query.isEmpty { messages[index].searching = query }
                    case .source(let source):
                        if !messages[index].sources.contains(source) { messages[index].sources.append(source) }
                    case .noWebSearch:
                        messages[index].searching = nil
                        failure = "La recherche web n'est pas activée pour ta clé : le prof répond sans (active-la dans la console Claude)."
                    }
                }
                if messages[index].text.isEmpty { messages[index].text = "Je n'ai pas de réponse, réessaie." }
            } catch {
                failure = error.localizedDescription
                if messages[index].text.isEmpty { messages.remove(at: index) }
            }
            answering = false
        }
    }
}

/// « Mes mots » : every word met in the explanations, to read again.
struct WordsView: View {
    @Environment(Store.self) private var store
    @State private var search = ""

    var body: some View {
        let shown = search.isEmpty ? store.words : store.words.filter {
            $0.mot.localizedCaseInsensitiveContains(search) || $0.definition.localizedCaseInsensitiveContains(search)
        }
        List {
            if store.words.isEmpty {
                Text("Les mots expliqués dans les articles (« Explique-moi simplement ») arrivent ici.")
                    .font(.system(size: 14)).foregroundStyle(Tint.muted)
            }
            ForEach(shown) { term in
                VStack(alignment: .leading, spacing: 4) {
                    Text(term.mot).font(.system(size: 16, weight: .bold))
                    Text(term.definition).font(.system(size: 15))
                    Text("Vu dans : \(term.from)").font(.system(size: 12)).foregroundStyle(Tint.muted).lineLimit(1)
                }
                .padding(.vertical, 4)
            }
            .onDelete { offsets in store.forget(Set(offsets.map { shown[$0].id })) }
        }
        .searchable(text: $search, prompt: "Chercher un mot")
        .navigationTitle("Mes mots (\(store.words.count))")
    }
}
