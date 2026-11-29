import SwiftUI

/// « Le fil » : the main news, one per screen, swiped from bottom to top like a video feed. Each card has
/// « pourquoi ça compte » written by the prof, and buttons to understand more, ask, or read the article.
struct FeedView: View {
    @Environment(Store.self) private var store
    @State private var items: [FeedItem] = []
    @State private var current: String?
    @State private var opened: Article?
    @State private var asking: Article?
    @State private var reading: URL?
    @State private var loading = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if items.isEmpty {
                VStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text("Chargement des dernières infos…").font(.system(size: 15)).foregroundStyle(.white.opacity(0.8))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            FeedCard(item: item, why: store.whyItMatters[item.story.lead.id], hasKey: store.hasKey,
                                     explain: { opened = item.story.lead },
                                     ask: { asking = item.story.lead },
                                     read: { reading = item.story.lead.link })
                                .containerRelativeFrame([.horizontal, .vertical])
                                .id(item.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $current)
                .scrollIndicators(.hidden)
                .ignoresSafeArea(edges: .top)
            }
            HStack(spacing: 10) {
                if let index = items.firstIndex(where: { $0.id == current }) {
                    Text("\(index + 1) / \(items.count)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                Button { Task { await load(force: true) } } label: {
                    Image(systemName: loading ? "hourglass" : "arrow.clockwise")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.black.opacity(0.35), in: Circle())
                }
                .accessibilityLabel("Recharger")
            }
            .padding(.trailing, 16)
            .padding(.top, 8)
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .tabBar)
        .statusBarHidden(true)
        .task { if items.isEmpty { await load(force: false) } }
        .onChange(of: current) { _, id in prefetch(from: id) }
        .sheet(item: $opened) { article in
            NavigationStack {
                ArticleView(article: article)
                    .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Fermer") { opened = nil } } }
            }
        }
        .sheet(item: $asking) { article in
            NavigationStack {
                TeacherView(article: article)
                    .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Fermer") { asking = nil } } }
            }
        }
        .sheet(item: $reading) { SafariView(url: $0).ignoresSafeArea() }
    }

    /// Gathers the rubrics and the plan, keeps each event once, puts first what is the most covered and the newest.
    private func load(force: Bool) async {
        loading = true
        async let a: Void = store.refresh("today", force: force)
        async let b: Void = store.refresh("economy", force: force)
        async let c: Void = store.refresh("politics", force: force)
        async let d: Void = store.refresh("world", force: force)
        async let e: Void = store.refresh("tech", force: force)
        async let f: Void = store.refreshPlan(force: force)
        _ = await (a, b, c, d, e, f)
        loading = false
        items = FeedItem.build(store)
        current = items.first?.id
        prefetch(from: current)
    }

    private func prefetch(from id: String?) {
        guard store.hasKey, let start = items.firstIndex(where: { $0.id == id }) ?? (items.isEmpty ? nil : 0) else { return }
        let next = items[start..<min(items.count, start + 5)].map(\.story.lead)
        Task { await store.explainBriefly(next) }
    }
}

struct FeedItem: Identifiable, Hashable {
    let story: Story
    let rubric: String
    /// The line of the savings plan it is about.
    var holding: String?
    var id: String { story.id }

    var label: String {
        if let holding { return "Ton épargne · \(holding)" }
        switch rubric {
        case "today": return "À la une"
        case "economy": return "Économie"
        case "politics": return "Politique"
        case "world": return "Monde"
        case "tech": return "Tech et IA"
        default: return "Info"
        }
    }

    var color: Color {
        if holding != nil { return Color(red: 0.86, green: 0.62, blue: 0.1) }
        switch rubric {
        case "economy": return Color(red: 0.0, green: 0.55, blue: 0.35)
        case "politics": return Color(red: 0.8, green: 0.2, blue: 0.25)
        case "world": return Color(red: 0.05, green: 0.55, blue: 0.65)
        case "tech": return Color(red: 0.5, green: 0.3, blue: 0.9)
        default: return Tint.accent
        }
    }

    @MainActor
    static func build(_ store: Store) -> [FeedItem] {
        var all: [FeedItem] = []
        for rubric in ["today", "economy", "politics", "world", "tech"] {
            all += store.stories(rubric).prefix(18).map { FeedItem(story: $0, rubric: rubric) }
        }
        for item in store.planFeed.prefix(12) {
            all.append(FeedItem(story: Story(articles: [item.article]), rubric: "plan", holding: item.holding.name))
        }
        func score(_ item: FeedItem) -> Double {
            let hours = Date.now.timeIntervalSince(item.story.newest) / 3600
            let fresh: Double = hours < 1 ? 4 : hours < 3 ? 3 : hours < 6 ? 2 : hours < 12 ? 1 : 0
            return Double(item.story.sources.count) * 3 + fresh + (item.holding != nil ? 2 : 0)
        }
        var seenIDs = Set<String>()
        var seenWords: [Set<String>] = []
        var out: [FeedItem] = []
        for item in all.sorted(by: { score($0) != score($1) ? score($0) > score($1) : $0.story.newest > $1.story.newest }) {
            let words = Clean.words(item.story.lead.title)
            guard seenIDs.insert(item.id).inserted,
                  !seenWords.contains(where: { $0.intersection(words).count >= 4 }) else { continue }
            seenWords.append(words)
            out.append(item)
        }
        return Array(out.prefix(80))
    }
}

struct FeedCard: View {
    let item: FeedItem
    let why: String?
    let hasKey: Bool
    let explain: () -> Void
    let ask: () -> Void
    let read: () -> Void

    private var article: Article { item.story.lead }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            background
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(item.label)
                            .font(.system(size: 12, weight: .heavy))
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(item.color, in: Capsule())
                        Text("\(article.source) · \(article.date.ago)")
                            .font(.system(size: 12, weight: .semibold))
                            .opacity(0.85)
                            .lineLimit(1)
                    }
                    Text(article.title)
                        .font(.system(size: 26, weight: .heavy))
                        .lineLimit(6)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                    if !article.summary.isEmpty {
                        Text(article.summary)
                            .font(.system(size: 15))
                            .opacity(0.9)
                            .lineLimit(4)
                    }
                    if let why {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
                            Text(why).font(.system(size: 14, weight: .semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .environment(\.colorScheme, .dark)
                    } else if hasKey {
                        HStack(spacing: 8) {
                            ProgressView().tint(.white).scaleEffect(0.8)
                            Text("Pourquoi ça compte…").font(.system(size: 13, weight: .medium)).opacity(0.7)
                        }
                    }
                    if item.story.sources.count > 1 {
                        Text("\(item.story.sources.count) journaux en parlent : \(item.story.sources.prefix(4).joined(separator: ", "))")
                            .font(.system(size: 12, weight: .semibold))
                            .opacity(0.75)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 18) {
                    action("lightbulb.max.fill", "Explique", explain)
                    action("graduationcap.fill", "Le prof", ask)
                    action("book.fill", "Lire", read)
                    ShareLink(item: article.link) {
                        VStack(spacing: 4) {
                            Image(systemName: "arrowshape.turn.up.right.fill").font(.system(size: 22))
                            Text("Partager").font(.system(size: 10, weight: .bold))
                        }
                    }
                }
                .frame(width: 60)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
        }
        .clipped()
    }

    /// The photo fills the card without changing its size (overlay on a flexible gradient).
    private var background: some View {
        LinearGradient(colors: [item.color.opacity(0.9), .black], startPoint: .top, endPoint: .bottom)
            .overlay {
                if let image = article.image {
                    AsyncImage(url: image) { phase in
                        if let picture = phase.image { picture.resizable().scaledToFill() } else { Color.clear }
                    }
                }
            }
            .overlay {
                LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.1), .black.opacity(0.75), .black.opacity(0.95)],
                               startPoint: .top, endPoint: .bottom)
            }
            .clipped()
    }

    private func action(_ icon: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 24))
                Text(label).font(.system(size: 10, weight: .bold))
            }
        }
        .buttonStyle(.plain)
    }
}
