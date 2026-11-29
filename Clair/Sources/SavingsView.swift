import Charts
import SwiftUI

// MARK: - Économie : three parts

struct EconomyView: View {
    @Environment(Store.self) private var store
    @AppStorage("economy.part") private var part = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("Partie", selection: $part) {
                Text("Mon épargne").tag(0)
                Text("Entreprises").tag(1)
                Text("Actu éco").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            switch part {
            case 1: CompaniesView()
            case 2: RubricView(rubricID: "economy")
            default: PlanView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Holding.self) { HoldingView(holding: $0) }
    }
}

// MARK: - Formats

enum Money {
    static func price(_ value: Double, _ currency: String) -> String {
        let digits = value >= 1000 ? 0 : (value >= 10 ? 2 : 4)
        let number = value.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "fr_FR")))
        switch currency {
        case "EUR": return number + " €"
        case "USD": return number + " $"
        case "GBp": return number + " p"
        default: return number
        }
    }

    static func percent(_ change: Double?) -> String {
        guard let change else { return "—" }
        return (change >= 0 ? "+" : "") + change.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR"))) + " %"
    }

    static func color(_ change: Double?) -> Color {
        guard let change else { return Tint.muted }
        return change >= 0 ? Tint.up : Tint.down
    }

    static func euros(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "fr_FR"))) + " €"
    }
}

extension Holding.Kind {
    var color: Color {
        switch self {
        case .action: return Tint.accent
        case .etf: return Color(red: 0.86, green: 0.62, blue: 0.1)
        case .crypto: return Color(red: 0.55, green: 0.3, blue: 0.95)
        case .autre: return Tint.muted
        }
    }

    var icon: String {
        switch self {
        case .action: return "building.2"
        case .etf: return "square.stack.3d.up"
        case .crypto: return "bitcoinsign.circle"
        case .autre: return "circle"
        }
    }

    /// What it means, for someone who starts.
    var lesson: String {
        switch self {
        case .action: return "Une action, c'est un petit morceau d'une entreprise : son prix suit ses résultats et ce que les investisseurs en attendent."
        case .etf: return "Un ETF achète d'un coup des centaines de titres (ou de l'or) : on ne dépend pas d'une seule entreprise."
        case .crypto: return "Une cryptomonnaie n'est adossée à aucune entreprise ni à aucun État : son prix peut bouger de 10 % en un jour."
        case .autre: return ""
        }
    }
}

// MARK: - Mon épargne

struct PlanView: View {
    @Environment(Store.self) private var store
    @State private var writing = false
    @State private var failure: String?
    @State private var editing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summary
                allocation
                SectionTitle("Tes lignes", detail: store.updated["plan"].map { "mis à jour \($0.ago)" })
                VStack(spacing: 0) {
                    ForEach(store.plan.holdings) { h in
                        NavigationLink(value: h) { HoldingRow(holding: h) }
                            .buttonStyle(.plain)
                        if h.id != store.plan.holdings.last?.id { Divider().overlay(Tint.line) }
                    }
                }
                pointCard
                SectionTitle("Les nouvelles de ton plan")
                let feed = store.planFeed
                if feed.isEmpty {
                    Empty(loading: store.isLoading("plan"), text: "Pas de nouvelle ces trois derniers jours.")
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(feed.prefix(30).enumerated()), id: \.element.article.id) { index, item in
                            NavigationLink(value: item.article) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(item.holding.name)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(item.holding.kind.color)
                                        .padding(.top, 10)
                                    ArticleRow(article: item.article)
                                }
                            }
                            .buttonStyle(.plain)
                            if index < min(30, feed.count) - 1 { Divider().overlay(Tint.line) }
                        }
                    }
                }
                Text("Clair décrit et explique ; ce n'est pas un conseil en investissement. Cours de Yahoo Finance, avec quelques minutes de retard.")
                    .font(.system(size: 12))
                    .foregroundStyle(Tint.muted)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .refreshable { await store.refreshPlan(force: true) }
        .task {
            await store.refreshPlan()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(180))
                guard !Task.isCancelled else { break }
                await store.refreshPlan(force: true)
            }
        }
        .sheet(isPresented: $editing) { EditPlanView() }
        .navigationTitle("Mon épargne")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton() } }
        .navigationDestination(for: Article.self) { ArticleView(article: $0) }
    }

    private var summary: some View {
        let plan = store.plan
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Ton plan d'épargne").font(.system(size: 15, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                Spacer()
                Button("Modifier") { editing = true }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Text("\(Money.euros(plan.total)) par mois")
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(.white)
            Text("\(plan.holdings.count) lignes · prochain achat le \(plan.next.formatted(.dateTime.day().month(.wide)))")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
            if let day = store.planDay {
                HStack(spacing: 6) {
                    Text("Aujourd'hui").font(.system(size: 13, weight: .semibold))
                    Text(Money.percent(day))
                        .font(.system(size: 13, weight: .heavy))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.white, in: Capsule())
                        .foregroundStyle(Money.color(day))
                    Text("en moyenne sur tes lignes").font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                }
                .foregroundStyle(.white)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Tint.accent, Color(red: 0.12, green: 0.2, blue: 0.75)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.top, 6)
    }

    private var allocation: some View {
        let plan = store.plan
        let kinds = Holding.Kind.allCases.filter { plan.share($0) > 0 }
        return VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(kinds, id: \.self) { kind in
                        kind.color.frame(width: max(4, geo.size.width * plan.share(kind) / 100 - 2))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 12)
            ForEach(kinds, id: \.self) { kind in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(kind.color).frame(width: 10, height: 10).padding(.top, 4)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(kind.label) · \(Int(plan.share(kind).rounded())) %")
                            .font(.system(size: 14, weight: .bold))
                        Text(kind.lesson).font(.system(size: 12.5)).foregroundStyle(Tint.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .background(Tint.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var pointCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Le point sur ton épargne", systemImage: "chart.bar.doc.horizontal")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Tint.accent)
                Spacer()
                if store.point("plan") != nil && !writing {
                    Button("Mettre à jour") { write(again: true) }.font(.system(size: 13, weight: .semibold))
                }
            }
            if let text = store.point("plan") {
                Written(text: text, size: 15)
            } else if writing {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Le prof regarde tes lignes et les dernières infos…").font(.system(size: 14)).foregroundStyle(Tint.muted)
                }
            } else {
                Text("Ce qui a bougé dans ton plan, pourquoi, et ce qu'il faut surveiller, expliqué simplement.")
                    .font(.system(size: 14)).foregroundStyle(Tint.muted)
                Button { write(again: false) } label: {
                    Text("Fais le point sur mon épargne")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Tint.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            if let failure { Text(failure).font(.system(size: 13)).foregroundStyle(Tint.down) }
        }
        .padding(16)
        .background(Tint.soft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func write(again: Bool) {
        writing = true
        failure = nil
        Task {
            do { _ = try await store.makePlanPoint(again: again) } catch { failure = error.localizedDescription }
            writing = false
        }
    }
}

struct HoldingRow: View {
    @Environment(Store.self) private var store
    let holding: Holding

    var body: some View {
        let history = store.histories[holding.symbol]
        HStack(spacing: 12) {
            Image(systemName: holding.kind.icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(holding.kind.color)
                .frame(width: 38, height: 38)
                .background(holding.kind.color.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(holding.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Tint.ink).lineLimit(1)
                Text("\(Money.euros(holding.amount))/mois · \(Int(store.plan.share(holding).rounded())) %")
                    .font(.system(size: 12.5)).foregroundStyle(Tint.muted)
            }
            Spacer(minLength: 6)
            if let history, history.points.count > 5 {
                Sparkline(points: history.points(days: 30).map(\.value), up: (history.change(days: 30) ?? 0) >= 0)
                    .frame(width: 54, height: 26)
            }
            VStack(alignment: .trailing, spacing: 3) {
                Text(history.map { Money.price($0.price, $0.currency) } ?? "…")
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(Tint.ink)
                Text(Money.percent(history?.day))
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(Money.color(history?.day))
            }
            .frame(minWidth: 70, alignment: .trailing)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

// MARK: - One line

struct HoldingView: View {
    @Environment(Store.self) private var store
    let holding: Holding
    @State private var range = 365
    @State private var writing = false
    @State private var failure: String?

    var body: some View {
        let history = store.histories[holding.symbol]
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Label(holding.kind.single, systemImage: holding.kind.icon)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(holding.kind.color)
                    Text("· \(holding.symbol) · \(Money.euros(holding.amount)) chaque mois")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Tint.muted)
                }
                Text(holding.about).font(.system(size: 15)).foregroundStyle(Tint.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let history { prices(history) }
                pointCard
                questions
                SectionTitle("Ses dernières nouvelles", detail: "Google Actualités")
                let stories = News.stories(store.planNews[holding.id] ?? [])
                if stories.isEmpty {
                    Empty(loading: store.isLoading(holding.id), text: "Pas de nouvelle ces trois derniers jours.")
                } else {
                    StoryList(stories: stories, limit: 20)
                }
                Text("Ce n'est pas un conseil en investissement.").font(.system(size: 12)).foregroundStyle(Tint.muted)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .navigationTitle(holding.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refreshHolding(holding) }
        .task { await store.refreshHolding(holding) }
    }

    private func prices(_ h: PriceHistory) -> some View {
        let shown = h.points(days: range)
        let up = (h.change(days: range) ?? 0) >= 0
        return VStack(alignment: .leading, spacing: 10) {
            Text(Money.price(h.price, h.currency)).font(.system(size: 32, weight: .heavy))
            Text("\(h.time.ago)").font(.system(size: 12)).foregroundStyle(Tint.muted)
            HStack(spacing: 8) {
                change("1 jour", h.day)
                change("1 semaine", h.change(days: 7))
                change("1 mois", h.change(days: 30))
                change("1 an", h.change(days: 365))
            }
            if shown.count > 2 {
                Chart(shown, id: \.date) { p in
                    LineMark(x: .value("Date", p.date), y: .value("Prix", p.value))
                        .foregroundStyle(up ? Tint.up : Tint.down)
                        .interpolationMethod(.monotone)
                    AreaMark(x: .value("Date", p.date), yStart: .value("min", shown.map(\.value).min() ?? 0), yEnd: .value("Prix", p.value))
                        .foregroundStyle(LinearGradient(colors: [(up ? Tint.up : Tint.down).opacity(0.18), .clear], startPoint: .top, endPoint: .bottom))
                }
                .chartYScale(domain: (shown.map(\.value).min() ?? 0)...(shown.map(\.value).max() ?? 1))
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
                .frame(height: 170)
                Picker("Période", selection: $range) {
                    Text("1 mois").tag(30)
                    Text("6 mois").tag(182)
                    Text("1 an").tag(365)
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(14)
        .background(Tint.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func change(_ label: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(Tint.muted)
            Text(Money.percent(value)).font(.system(size: 14, weight: .heavy)).foregroundStyle(Money.color(value))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pointCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Le point sur \(holding.name)", systemImage: "doc.text.magnifyingglass")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Tint.accent)
                    .lineLimit(1)
                Spacer()
                if store.point(holding.id) != nil && !writing {
                    Button("Mettre à jour") { write(again: true) }.font(.system(size: 13, weight: .semibold))
                }
            }
            if let text = store.point(holding.id) {
                Written(text: text, size: 15)
            } else if writing {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Le prof cherche les dernières infos…").font(.system(size: 14)).foregroundStyle(Tint.muted)
                }
            } else {
                Text("Ce que c'est, ce qui s'est passé ces dernières semaines, pourquoi le prix a bougé, ce qu'il faut surveiller.")
                    .font(.system(size: 14)).foregroundStyle(Tint.muted)
                Button { write(again: false) } label: {
                    Text("Fais le point")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Tint.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            if let failure { Text(failure).font(.system(size: 13)).foregroundStyle(Tint.down) }
        }
        .padding(16)
        .background(Tint.soft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var questions: some View {
        let list: [String]
        switch holding.kind {
        case .crypto:
            list = ["Pourquoi \(holding.name) bouge autant ?", "Qu'est-ce qui fait monter ou baisser \(holding.name) ?", "C'est quoi une blockchain ?"]
        case .etf:
            list = ["Que s'est-il passé ce mois-ci pour « \(holding.name) » ?", "C'est quoi un ETF, simplement ?", "Que veut dire « Acc » ?"]
        default:
            list = ["Comment \(holding.name) gagne de l'argent ?", "Pourquoi l'action \(holding.name) a bougé ce mois-ci ?", "Quand sont les prochains résultats de \(holding.name) ?"]
        }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(list, id: \.self) { q in
                    NavigationLink { TeacherView(start: q) } label: {
                        Text(q).font(.system(size: 13, weight: .semibold)).foregroundStyle(Tint.accent)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Tint.soft, in: Capsule())
                    }
                }
            }
        }
    }

    private func write(again: Bool) {
        writing = true
        failure = nil
        Task {
            do { _ = try await store.makeHoldingPoint(holding, again: again) } catch { failure = error.localizedDescription }
            writing = false
        }
    }
}

// MARK: - Change the plan

struct EditPlanView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var plan = SavingsPlan.start
    @State private var adding = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($plan.holdings) { $h in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(h.name).font(.system(size: 15, weight: .semibold))
                                Text("\(h.kind.single) · \(h.symbol)").font(.system(size: 12)).foregroundStyle(Tint.muted)
                            }
                            Spacer()
                            TextField("€", value: $h.amount, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 70)
                            Text("€")
                        }
                    }
                    .onDelete { plan.holdings.remove(atOffsets: $0) }
                    .onMove { plan.holdings.move(fromOffsets: $0, toOffset: $1) }
                    Button { adding = true } label: { Label("Ajouter une ligne", systemImage: "plus.circle.fill") }
                } header: {
                    Text("\(Money.euros(plan.total)) par mois")
                } footer: {
                    Text("Glisse une ligne vers la gauche pour la retirer. Le montant est celui versé chaque mois.")
                }
                Section {
                    Stepper("Le \(plan.day) de chaque mois", value: $plan.day, in: 1...28)
                } header: {
                    Text("Jour d'achat")
                }
                Section {
                    Button("Revenir au plan envoyé le 29 novembre", role: .destructive) { plan = SavingsPlan.start }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Mon plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Enregistrer") {
                        store.updatePlan { $0 = plan }
                        Task { await store.refreshPlan(force: true) }
                        dismiss()
                    }
                    .bold()
                }
            }
            .sheet(isPresented: $adding) {
                AddHoldingView { plan.holdings.append($0) }
            }
            .onAppear { plan = store.plan }
        }
    }
}

/// Finds a share, a fund or a crypto by its name, then asks the monthly amount.
struct AddHoldingView: View {
    @Environment(\.dismiss) private var dismiss
    let add: (Holding) -> Void
    @State private var text = ""
    @State private var hits: [SymbolHit] = []
    @State private var picked: SymbolHit?
    @State private var amount: Double = 20
    @State private var searching = false

    var body: some View {
        NavigationStack {
            Form {
                if let picked {
                    Section {
                        Text(picked.name).font(.system(size: 16, weight: .semibold))
                        Text("\(picked.kind.single) · \(picked.symbol) · \(picked.exchange)").font(.footnote).foregroundStyle(Tint.muted)
                        HStack {
                            Text("Chaque mois")
                            Spacer()
                            TextField("€", value: $amount, format: .number).keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing).frame(width: 80)
                            Text("€")
                        }
                    }
                    Section {
                        Button("Ajouter à mon plan") {
                            add(Holding(name: picked.name, symbol: picked.symbol, amount: amount, kind: picked.kind,
                                        query: "\"\(picked.name)\"", about: picked.kind.lesson))
                            dismiss()
                        }
                        .bold()
                        Button("Choisir une autre", role: .cancel) { self.picked = nil }
                    }
                } else {
                    Section {
                        TextField("Nom : Nvidia, MSCI World, Bitcoin…", text: $text)
                            .autocorrectionDisabled()
                            .onSubmit { search() }
                        Button("Chercher") { search() }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if searching { ProgressView() }
                    Section {
                        ForEach(hits) { hit in
                            Button { picked = hit } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hit.name).foregroundStyle(Tint.ink)
                                    Text("\(hit.kind.single) · \(hit.symbol) · \(hit.exchange)").font(.footnote).foregroundStyle(Tint.muted)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Nouvelle ligne")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Annuler") { dismiss() } } }
        }
    }

    private func search() {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        searching = true
        Task {
            hits = await News.search(query)
            searching = false
        }
    }
}
