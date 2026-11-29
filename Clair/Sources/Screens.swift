import Charts
import SwiftUI

// MARK: - Aujourd'hui

struct TodayView: View {
    @Environment(Store.self) private var store
    @State private var briefError: String?
    @State private var writingBrief = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                briefCard
                SectionTitle("À la une", detail: store.updated["today"].map { "mis à jour \($0.ago)" })
                let stories = store.stories("today")
                if stories.isEmpty {
                    Empty(loading: store.isLoading("today"))
                } else {
                    StoryList(stories: stories, limit: 14)
                }
                MarketStrip(symbols: ["^FCHI", "EURUSD=X", "BZ=F", "GC=F"])
                SectionTitle("Dans le monde")
                let world = store.stories("world")
                if world.isEmpty {
                    Empty(loading: store.isLoading("world"))
                } else {
                    StoryList(stories: world, limit: 8)
                }
                history
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .refreshable {
            async let a: Void = store.refresh("today", force: true)
            async let b: Void = store.refresh("world", force: true)
            async let c: Void = store.refreshMarkets()
            _ = await (a, b, c)
        }
        .task {
            async let a: Void = store.refresh("today")
            async let b: Void = store.refresh("world")
            async let c: Void = store.refreshMarkets()
            async let d: Void = store.refreshHistory()
            _ = await (a, b, c, d)
        }
        .task {
            // Live: the front page reloads by itself every three minutes while it is on screen.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(180))
                guard !Task.isCancelled else { break }
                await store.refresh("today", force: true)
                await store.refreshMarkets()
            }
        }
        .navigationTitle("Aujourd'hui")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton() } }
        .navigationDestination(for: Article.self) { ArticleView(article: $0) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(Tint.ink)
            Text("Les infos en direct, expliquées simplement.")
                .font(.system(size: 14))
                .foregroundStyle(Tint.muted)
        }
        .padding(.top, 8)
    }

    /// « Le point du jour » written by the prof from the stories most covered right now.
    private var briefCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Le point du jour", systemImage: "sun.horizon")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Tint.accent)
                Spacer()
                if store.todaysBrief != nil && !writingBrief {
                    Button("Mettre à jour") { write(again: true) }
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            if let text = store.todaysBrief {
                Written(text: text, size: 15)
            } else if writingBrief {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Le prof prépare ton point…").font(.system(size: 14)).foregroundStyle(Tint.muted)
                }
            } else {
                Text("Les sujets dont tout le monde parle, expliqués en quelques lignes, avec le mot du jour.")
                    .font(.system(size: 14))
                    .foregroundStyle(Tint.muted)
                Button { write(again: false) } label: {
                    Text("Explique-moi l'actu du jour")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Tint.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            if let briefError {
                Text(briefError).font(.system(size: 13)).foregroundStyle(Tint.down)
            }
        }
        .padding(16)
        .background(Tint.soft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func write(again: Bool) {
        writingBrief = true
        briefError = nil
        Task {
            do { _ = try await store.makeBrief(again: again) } catch { briefError = error.localizedDescription }
            writingBrief = false
        }
    }

    @ViewBuilder private var history: some View {
        if !store.history.isEmpty {
            SectionTitle("Ce jour-là", detail: "Wikipédia")
            VStack(alignment: .leading, spacing: 12) {
                ForEach(store.history.prefix(4)) { event in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(String(event.year))
                            .font(.system(size: 15, weight: .heavy))
                            .foregroundStyle(Tint.accent)
                            .frame(width: 48, alignment: .leading)
                        Text(event.text)
                            .font(.system(size: 14))
                            .foregroundStyle(Tint.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                NavigationLink {
                    TeacherView(start: "Raconte-moi simplement ce qui s'est passé un \(Date.now.formatted(.dateTime.day().month(.wide))) dans l'histoire, et pourquoi c'est important.")
                } label: {
                    Label("En parler avec le prof", systemImage: "graduationcap")
                        .font(.system(size: 14, weight: .semibold))
                }
            }
            .padding(16)
            .background(Tint.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

// MARK: - Économie, Politique

struct RubricView: View {
    @Environment(Store.self) private var store
    let rubricID: String

    private var title: String { store.sources.rubric(rubricID)?.title ?? "" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                intro
                if rubricID == "economy" {
                    SectionTitle("Les marchés", detail: "en direct, quelques minutes de retard")
                    MarketGrid()
                }
                SectionTitle("Les dernières infos", detail: store.updated[rubricID].map { "mis à jour \($0.ago)" })
                let stories = store.stories(rubricID)
                if stories.isEmpty {
                    Empty(loading: store.isLoading(rubricID))
                } else {
                    StoryList(stories: stories)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .refreshable {
            await store.refresh(rubricID, force: true)
            if rubricID == "economy" { await store.refreshMarkets() }
        }
        .task {
            await store.refresh(rubricID)
            if rubricID == "economy" { await store.refreshMarkets() }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(180))
                guard !Task.isCancelled else { break }
                await store.refresh(rubricID, force: true)
                if rubricID == "economy" { await store.refreshMarkets() }
            }
        }
        .navigationTitle(title)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton() } }
        .navigationDestination(for: Article.self) { ArticleView(article: $0) }
    }

    private var intro: some View {
        let questions = rubricID == "economy"
            ? ["C'est quoi l'inflation ?", "Comment marche le budget de l'État ?", "C'est quoi une récession ?", "Pourquoi les taux d'intérêt comptent ?"]
            : ["Comment marche l'Assemblée nationale ?", "Qui fait quoi : président, Premier ministre ?", "C'est quoi le 49.3 ?", "Comment se vote une loi ?"]
        return VStack(alignment: .leading, spacing: 10) {
            Text(rubricID == "economy" ? "L'économie de la France, en direct" : "La politique française, en direct")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Tint.muted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(questions, id: \.self) { q in
                        NavigationLink { TeacherView(start: q) } label: {
                            Text(q)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Tint.accent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Tint.soft, in: Capsule())
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Markets

private func price(_ value: Double, _ currency: String) -> String {
    let digits = value >= 1000 ? 0 : (value >= 10 ? 2 : 4)
    let number = value.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "fr_FR")))
    switch currency {
    case "EUR": return number + " €"
    case "USD": return number + " $"
    default: return number
    }
}

private func percent(_ change: Double) -> String {
    (change >= 0 ? "+" : "") + change.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "fr_FR"))) + " %"
}

struct MarketStrip: View {
    @Environment(Store.self) private var store
    let symbols: [String]

    var body: some View {
        let markets = store.sources.markets.filter { symbols.contains($0.symbol) }
        if markets.contains(where: { store.quotes[$0.symbol] != nil }) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(markets) { market in
                        if let q = store.quotes[market.symbol] {
                            NavigationLink { MarketView(market: market) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(market.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Tint.muted)
                                    Text(price(q.price, market.symbol == "EURUSD=X" ? "" : q.currency))
                                        .font(.system(size: 15, weight: .bold)).foregroundStyle(Tint.ink)
                                    Text(percent(q.change)).font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(q.change >= 0 ? Tint.up : Tint.down)
                                }
                                .padding(12)
                                .background(Tint.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

struct MarketGrid: View {
    @Environment(Store.self) private var store

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(store.sources.markets) { market in
                NavigationLink { MarketView(market: market) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(market.name).font(.system(size: 13, weight: .bold)).foregroundStyle(Tint.ink)
                        if let q = store.quotes[market.symbol] {
                            Text(price(q.price, market.symbol == "EURUSD=X" ? "" : q.currency))
                                .font(.system(size: 17, weight: .heavy)).foregroundStyle(Tint.ink)
                            Text(percent(q.change) + " sur un jour").font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(q.change >= 0 ? Tint.up : Tint.down)
                        } else {
                            Text("—").font(.system(size: 17, weight: .heavy)).foregroundStyle(Tint.muted)
                        }
                        Text(market.about).font(.system(size: 11)).foregroundStyle(Tint.muted).lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Tint.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct Sparkline: View {
    let points: [Double]
    let up: Bool

    var body: some View {
        Chart(Array(points.enumerated()), id: \.offset) { index, value in
            LineMark(x: .value("t", index), y: .value("prix", value))
                .foregroundStyle(up ? Tint.up : Tint.down)
                .interpolationMethod(.monotone)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: (points.min() ?? 0)...(points.max() ?? 1))
    }
}

struct MarketView: View {
    @Environment(Store.self) private var store
    let market: Market

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(market.about).font(.system(size: 15)).foregroundStyle(Tint.muted)
                if let q = store.quotes[market.symbol] {
                    Text(price(q.price, market.symbol == "EURUSD=X" ? "" : q.currency))
                        .font(.system(size: 34, weight: .heavy))
                    Text("\(percent(q.change)) depuis la clôture d'hier · \(q.time.ago)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(q.change >= 0 ? Tint.up : Tint.down)
                    if q.points.count > 2 {
                        Sparkline(points: q.points, up: q.change >= 0).frame(height: 140)
                    }
                }
                NavigationLink {
                    TeacherView(start: "Explique-moi simplement ce qu'est « \(market.name) », pourquoi ça bouge, et ce que ça change pour moi.")
                } label: {
                    Label("Comprendre avec le prof", systemImage: "graduationcap")
                        .font(.system(size: 15, weight: .semibold))
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(market.name)
        .task { await store.refreshMarkets() }
    }
}

// MARK: - Entreprises

struct CompaniesView: View {
    @Environment(Store.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Les plus grandes entreprises du monde : ce qu'elles font, leur action en Bourse et leurs dernières nouvelles.")
                    .font(.system(size: 15))
                    .foregroundStyle(Tint.muted)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(store.sources.companies) { company in
                        NavigationLink { CompanyView(company: company) } label: { CompanyCard(company: company) }
                            .buttonStyle(.plain)
                    }
                }
                SectionTitle("Tech et intelligence artificielle", detail: store.updated["tech"].map { "mis à jour \($0.ago)" })
                let stories = store.stories("tech")
                if stories.isEmpty {
                    Empty(loading: store.isLoading("tech"))
                } else {
                    StoryList(stories: stories, limit: 15)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .refreshable {
            async let a: Void = store.refresh("tech", force: true)
            async let b: Void = store.refreshMarkets()
            _ = await (a, b)
        }
        .task {
            async let a: Void = store.refresh("tech")
            async let b: Void = store.refreshMarkets()
            _ = await (a, b)
        }
        .navigationTitle("Entreprises")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton() } }
        .navigationDestination(for: Article.self) { ArticleView(article: $0) }
    }
}

struct CompanyCard: View {
    @Environment(Store.self) private var store
    let company: Company

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(company.name).font(.system(size: 15, weight: .bold)).foregroundStyle(Tint.ink)
            Text(company.about).font(.system(size: 11)).foregroundStyle(Tint.muted).lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 2)
            if let symbol = company.symbol, let q = store.quotes[symbol] {
                HStack(spacing: 6) {
                    Text(price(q.price, q.currency)).font(.system(size: 13, weight: .bold)).foregroundStyle(Tint.ink)
                    Text(percent(q.change)).font(.system(size: 12, weight: .bold))
                        .foregroundStyle(q.change >= 0 ? Tint.up : Tint.down)
                }
            } else if company.symbol == nil {
                Text("Non cotée").font(.system(size: 12, weight: .semibold)).foregroundStyle(Tint.muted)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .padding(12)
        .background(Tint.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct CompanyView: View {
    @Environment(Store.self) private var store
    let company: Company

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(company.about.prefix(1).uppercased() + company.about.dropFirst())
                    .font(.system(size: 15)).foregroundStyle(Tint.muted)
                if let symbol = company.symbol, let q = store.quotes[symbol] {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Action en Bourse (\(symbol))").font(.system(size: 12, weight: .semibold)).foregroundStyle(Tint.muted)
                        Text(price(q.price, q.currency)).font(.system(size: 30, weight: .heavy))
                        Text("\(percent(q.change)) sur un jour · \(q.time.ago)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(q.change >= 0 ? Tint.up : Tint.down)
                        if q.points.count > 2 { Sparkline(points: q.points, up: q.change >= 0).frame(height: 110) }
                    }
                    .padding(14)
                    .background(Tint.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else if company.symbol == nil {
                    Text("Cette entreprise n'est pas cotée en Bourse : on ne peut pas acheter ses actions librement, sa valeur se lit dans ses levées de fonds.")
                        .font(.system(size: 14)).foregroundStyle(Tint.ink)
                        .padding(14)
                        .background(Tint.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["Comment \(company.name) gagne de l'argent ?", "Que se passe-t-il chez \(company.name) en ce moment ?",
                                 "Qui dirige \(company.name) ?"], id: \.self) { q in
                            NavigationLink { TeacherView(start: q) } label: {
                                Text(q).font(.system(size: 13, weight: .semibold)).foregroundStyle(Tint.accent)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(Tint.soft, in: Capsule())
                            }
                        }
                    }
                }
                SectionTitle("Ses dernières nouvelles", detail: "Google Actualités")
                let stories = News.stories(store.companyNews[company.id] ?? [])
                if stories.isEmpty {
                    Empty(loading: store.isLoading(company.id), text: "Pas de nouvelle ces trois derniers jours.")
                } else {
                    StoryList(stories: stories, limit: 25)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .refreshable { await store.refreshCompany(company, force: true) }
        .task { await store.refreshCompany(company) }
        .navigationTitle(company.name)
    }
}
