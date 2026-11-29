import Foundation
import Observation

/// What the screens show: the live news of each rubric, the markets, the companies, « ce jour-là »,
/// and what is kept on the phone (explanations already asked, « Mes mots », the point of the day).
@MainActor @Observable
final class Store {
    static let shared = Store()

    let sources = Sources.bundled

    private(set) var articles: [String: [Article]] = [:]
    private(set) var updated: [String: Date] = [:]
    private(set) var loading: Set<String> = []
    private(set) var quotes: [String: Quote] = [:]
    private(set) var companyNews: [String: [Article]] = [:]
    private(set) var history: [HistoryEvent] = []
    private(set) var explanations: [String: Explanation] = [:]
    private(set) var words: [SavedTerm] = []
    private(set) var brief: (day: String, text: String)?

    // Mon épargne
    private(set) var plan: SavingsPlan = SavingsPlan.load()
    private(set) var histories: [String: PriceHistory] = [:]
    private(set) var planNews: [String: [Article]] = [:]
    /// « Le point » written by Claude, per day: "plan" for the whole plan, else the holding id.
    private(set) var points: [String: [String]] = [:]
    /// « Pourquoi ça compte » of the feed, per article.
    private(set) var whyItMatters: [String: String] = [:]
    @ObservationIgnored private var asking: Set<String> = []

    /// The key is in the Keychain (asked once in the settings).
    var hasKey = Keychain.key() != nil

    private init() {
        explanations = Self.read([String: Explanation].self, "explications") ?? [:]
        words = Self.read([SavedTerm].self, "mots") ?? []
        if let saved = Self.read([String].self, "point"), saved.count == 2 { brief = (saved[0], saved[1]) }
        points = Self.read([String: [String]].self, "points") ?? [:]
        whyItMatters = Self.read([String: String].self, "pourquoi") ?? [:]
        if !FileManager.default.fileExists(atPath: SavingsPlan.file.path) { plan.save() }
    }

    private static var today: String { Date.now.formatted(.iso8601.year().month().day()) }

    // MARK: Mon épargne

    /// Changes the plan and keeps it on the phone.
    func updatePlan(_ change: (inout SavingsPlan) -> Void) {
        change(&plan)
        plan.save()
    }

    func refreshPlan(force: Bool = false) async {
        guard !loading.contains("plan") else { return }
        if !force, let last = updated["plan"], Date.now.timeIntervalSince(last) < 120 { return }
        loading.insert("plan")
        let holdings = plan.holdings
        async let prices = News.histories(holdings.map(\.symbol))
        let news = await withTaskGroup(of: (String, [Article]).self) { group in
            for h in holdings {
                group.addTask {
                    let company = Company(id: h.id, name: h.name, query: h.query, symbol: h.symbol, about: h.about,
                                          trusted: h.kind == .etf)
                    return (h.id, await News.articles(about: company))
                }
            }
            var out: [String: [Article]] = [:]
            for await (id, list) in group { out[id] = list }
            return out
        }
        let fresh = await prices
        histories.merge(fresh) { _, new in new }
        planNews.merge(news) { old, new in new.isEmpty ? old : new }
        loading.remove("plan")
        updated["plan"] = .now
    }

    func refreshHolding(_ holding: Holding) async {
        guard !loading.contains(holding.id) else { return }
        loading.insert(holding.id)
        async let price = News.history(holding.symbol)
        let company = Company(id: holding.id, name: holding.name, query: holding.query, symbol: holding.symbol,
                              about: holding.about, trusted: holding.kind == .etf)
        let list = await News.articles(about: company)
        if let p = await price { histories[holding.symbol] = p }
        if !list.isEmpty { planNews[holding.id] = list }
        loading.remove(holding.id)
    }

    /// All the news of the plan, newest first, each with the line it is about.
    var planFeed: [(holding: Holding, article: Article)] {
        var seen = Set<String>()
        var out: [(holding: Holding, article: Article)] = []
        for h in plan.holdings {
            for a in (planNews[h.id] ?? []).prefix(8) where seen.insert(a.id).inserted { out.append((h, a)) }
        }
        return out.sorted { $0.article.date > $1.article.date }
    }

    /// Average move of the day, each line weighted by its monthly amount.
    var planDay: Double? {
        let lines = plan.holdings.compactMap { h in histories[h.symbol]?.day.map { (h.amount, $0) } }
        let weight = lines.reduce(0) { $0 + $1.0 }
        guard weight > 0 else { return nil }
        return lines.reduce(0) { $0 + $1.0 * $1.1 } / weight
    }

    func point(_ id: String) -> String? {
        guard let saved = points[id], saved.count == 2, saved[0] == Self.today else { return nil }
        return saved[1]
    }

    private func line(_ h: Holding) -> AI.Line {
        AI.Line(holding: h, history: histories[h.symbol], headlines: (planNews[h.id] ?? []).prefix(3).map(\.title))
    }

    func makePlanPoint(again: Bool = false) async throws -> String {
        if !again, let done = point("plan") { return done }
        guard let ai = AI() else { throw AI.Failure.noKey }
        if histories.isEmpty || planNews.isEmpty { await refreshPlan(force: true) }
        let text = try await ai.planPoint(plan.holdings.map(line))
        points["plan"] = [Self.today, text]
        Self.write(points, "points")
        return text
    }

    func makeHoldingPoint(_ h: Holding, again: Bool = false) async throws -> String {
        if !again, let done = point(h.id) { return done }
        guard let ai = AI() else { throw AI.Failure.noKey }
        let text = try await ai.holdingPoint(line(h))
        points[h.id] = [Self.today, text]
        Self.write(points, "points")
        return text
    }

    // MARK: Le fil

    /// Asks Claude for the « pourquoi ça compte » of the next articles of the feed (by five, once each).
    func explainBriefly(_ articles: [Article]) async {
        let missing = articles.filter { whyItMatters[$0.id] == nil && !asking.contains($0.id) }
        guard !missing.isEmpty, let ai = AI() else { return }
        let batch = Array(missing.prefix(5))
        batch.forEach { asking.insert($0.id) }
        defer { batch.forEach { asking.remove($0.id) } }
        guard let lines = try? await ai.whyItMatters(batch) else { return }
        for (a, line) in zip(batch, lines) where !line.isEmpty { whyItMatters[a.id] = line }
        if whyItMatters.count > 600 {
            whyItMatters = Dictionary(uniqueKeysWithValues: whyItMatters.suffix(400).map { ($0.key, $0.value) })
        }
        Self.write(whyItMatters, "pourquoi")
    }

    // MARK: Live news

    func articles(_ rubric: String) -> [Article] { articles[rubric] ?? [] }

    func stories(_ rubric: String) -> [Story] { News.stories(articles(rubric)) }

    /// Reloads a rubric when it is older than two minutes (or always with `force`).
    func refresh(_ rubricID: String, force: Bool = false) async {
        guard let rubric = sources.rubric(rubricID), !loading.contains(rubricID) else { return }
        if !force, let last = updated[rubricID], Date.now.timeIntervalSince(last) < 120 { return }
        loading.insert(rubricID)
        let list = await News.articles(of: rubric, maxAge: rubricID == "today" ? 30 * 3600 : 48 * 3600)
        loading.remove(rubricID)
        if !list.isEmpty || articles[rubricID] == nil { articles[rubricID] = list }
        updated[rubricID] = .now
    }

    func refreshMarkets() async {
        let symbols = sources.markets.map(\.symbol) + sources.companies.compactMap(\.symbol)
        let fresh = await News.quotes(symbols)
        quotes.merge(fresh) { _, new in new }
    }

    func refreshCompany(_ company: Company, force: Bool = false) async {
        guard !loading.contains(company.id) else { return }
        if !force, let last = updated[company.id], Date.now.timeIntervalSince(last) < 300 { return }
        loading.insert(company.id)
        let list = await News.articles(about: company)
        loading.remove(company.id)
        companyNews[company.id] = list
        updated[company.id] = .now
        if let symbol = company.symbol, let q = await News.quote(symbol) { quotes[symbol] = q }
    }

    func refreshHistory() async {
        guard history.isEmpty else { return }
        history = await News.onThisDay()
    }

    func isLoading(_ id: String) -> Bool { loading.contains(id) }

    // MARK: Explanations

    func explanation(for article: Article) -> Explanation? { explanations[article.id] }

    func explain(_ article: Article) async throws -> Explanation {
        if let done = explanations[article.id] { return done }
        guard let ai = AI() else { throw AI.Failure.noKey }
        let explanation = try await ai.explain(article)
        explanations[article.id] = explanation
        if explanations.count > 300 { explanations = Dictionary(uniqueKeysWithValues: explanations.suffix(250).map { ($0.key, $0.value) }) }
        Self.write(explanations, "explications")
        keep(explanation.mots, from: article.title)
        return explanation
    }

    /// « Le point du jour », written once a day (or again on demand).
    func makeBrief(again: Bool = false) async throws -> String {
        let day = Date.now.formatted(.iso8601.year().month().day())
        if !again, let brief, brief.day == day { return brief.text }
        guard let ai = AI() else { throw AI.Failure.noKey }
        if articles("today").isEmpty { await refresh("today", force: true) }
        let text = try await ai.brief(stories("today"))
        brief = (day, text)
        Self.write([day, text], "point")
        return text
    }

    var todaysBrief: String? {
        let day = Date.now.formatted(.iso8601.year().month().day())
        return brief?.day == day ? brief?.text : nil
    }

    // MARK: Mes mots

    func keep(_ terms: [Term], from title: String) {
        for term in terms where !term.mot.isEmpty && !words.contains(where: { $0.id == term.id }) {
            words.insert(SavedTerm(mot: term.mot, definition: term.definition, from: title, date: .now), at: 0)
        }
        Self.write(words, "mots")
    }

    func forget(_ ids: Set<String>) {
        words.removeAll { ids.contains($0.id) }
        Self.write(words, "mots")
    }

    // MARK: Key

    func saveKey(_ key: String) -> Bool {
        let ok = Keychain.save(key)
        hasKey = Keychain.key() != nil
        return ok
    }

    func removeKey() {
        Keychain.remove()
        hasKey = false
    }

    // MARK: Files

    private static var folder: URL { URL.documentsDirectory }

    private static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name + ".json")) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    private static func write<T: Encodable>(_ value: T, _ name: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: folder.appendingPathComponent(name + ".json"), options: .atomic)
    }
}

/// Opens an article from a notification.
@MainActor @Observable
final class Router {
    static let shared = Router()
    var tab = 0
    var opened: Article?
    /// A line of the plan, opened from an alert.
    var holding: Holding?
}
