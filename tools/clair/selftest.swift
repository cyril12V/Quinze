// Essai réel sur un Mac de GitHub : lit les vraies sources avec le code de l'app (Model.swift + News.swift)
// et affiche ce que verrait l'écran « Aujourd'hui ». Lancé par .github/workflows/clair-sources.yml.
import Foundation

@main
struct SelfTest {
    static func main() async {
        let data = try! Data(contentsOf: URL(fileURLWithPath: "Clair/Resources/sources.json"))
        let sources = try! JSONDecoder().decode(Sources.self, from: data)
        for rubric in sources.rubrics {
            let list = await News.articles(of: rubric, maxAge: 30 * 3600)
            let stories = News.stories(list)
            print("== \(rubric.title) : \(list.count) articles, \(stories.count) sujets")
            for s in stories.prefix(6) {
                let a = s.lead
                print("  [\(s.sources.count)] \(a.title) — \(a.source), \(a.date.formatted(date: .omitted, time: .shortened))\(a.image == nil ? "" : " 🖼")")
                if !a.summary.isEmpty { print("      \(a.summary.prefix(110))") }
            }
            let big = stories.filter { s in
                let first = s.articles.map(\.date).min() ?? s.newest
                return Date.now.timeIntervalSince(s.newest) < 3 * 3600 && Date.now.timeIntervalSince(first) < 8 * 3600 && s.sources.count >= 4
            }
            print("  grosses infos maintenant : \(big.map { $0.lead.title.prefix(50) })")
        }
        for c in sources.companies.prefix(3) + sources.companies.suffix(6).prefix(2) {
            let list = await News.articles(about: c)
            print("== \(c.name) : \(list.count) articles ; \(list.prefix(3).map { "\($0.title.prefix(60)) (\($0.source))" })")
        }
        let quotes = await News.quotes(sources.markets.map(\.symbol) + ["AAPL", "MC.PA"])
        for (symbol, q) in quotes.sorted(by: { $0.key < $1.key }) {
            print("€ \(symbol) \(q.price) \(q.currency) \(String(format: "%+.2f", q.change)) % ; \(q.points.count) points")
        }
        let history = await News.onThisDay()
        print("Ce jour-là : \(history.prefix(3).map { "\($0.year) \($0.text.prefix(50))" })")
        let plan = SavingsPlan.start
        let prices = await News.histories(plan.holdings.map(\.symbol))
        for h in plan.holdings {
            guard let p = prices[h.symbol] else { print("PLAN \(h.name) : pas de cours"); continue }
            func pc(_ v: Double?) -> String { v.map { String(format: "%+.1f %%", $0) } ?? "?" }
            print("PLAN \(h.name) \(p.price) \(p.currency) jour \(pc(p.day)) semaine \(pc(p.change(days: 7))) mois \(pc(p.change(days: 30))) an \(pc(p.change(days: 365))) (\(p.points.count) jours)")
            let company = Company(id: h.id, name: h.name, query: h.query, symbol: h.symbol, about: h.about, trusted: h.kind == .etf)
            let news = await News.articles(about: company)
            print("     \(news.count) nouvelles : \(news.prefix(2).map { "\($0.title.prefix(55)) (\($0.source))" })")
        }
        print("Recherche « nvidia » : \(await News.search("nvidia").prefix(3).map { "\($0.symbol) \($0.kind)" })")
        print("Entités : " + Clean.text("L&#xE9;gislatives&#xA0;: l&rsquo;Assembl&eacute;e &amp; le S&#233;nat <b>vote</b>"))
    }
}
