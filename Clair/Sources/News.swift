import Foundation

/// Everything that comes from the Internet, live: newspapers (RSS), Google Actualités, the markets (Yahoo),
/// « ce jour-là » (Wikipédia). No key, no account. A source that does not answer is simply skipped.
enum News {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Clair/1.0",
            "Accept-Language": "fr-FR,fr;q=0.9"
        ]
        return URLSession(configuration: configuration)
    }()

    static func fetch(_ url: URL) async -> Data? {
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return data
    }

    // MARK: Articles

    /// All the articles of a rubric, newest first, without duplicates, at most `maxAge` old.
    static func articles(of rubric: Rubric, maxAge: TimeInterval = 48 * 3600) async -> [Article] {
        await withTaskGroup(of: [Article].self) { group in
            for feed in rubric.feeds { group.addTask { await articles(of: feed) } }
            var all: [Article] = []
            for await list in group { all += list }
            return tidy(all, maxAge: maxAge)
        }
    }

    static func articles(of feed: Feed) async -> [Article] {
        guard let data = await fetch(feed.url) else { return [] }
        let list = RSS.parse(data, defaultSource: feed.name, google: feed.google == true)
        return feed.trusted == true ? list.filter { trusted($0.source) } : list
    }

    /// Well-known French-language newsrooms, for the rubrics fed by Google Actualités.
    private static let newsrooms = [
        "le monde", "les echos", "le figaro", "liberation", "bfmtv", "franceinfo", "france info", "france 24", "france inter",
        "france culture", "bfm", "le parisien", "ouest-france", "ouest france", "20 minutes", "l'express", "le point",
        "l'obs", "challenges", "la tribune", "capital", "l'usine nouvelle", "courrier international", "rfi", "tf1",
        "europe 1", "rtl", "le journal du dimanche", "le jdd", "la croix", "l'humanite", "mediapart", "huffpost",
        "le huffington post", "public senat", "lcp", "la depeche", "sud ouest", "le telegramme", "la voix du nord",
        "le progres", "le dauphine", "midi libre", "nice-matin", "numerama", "les numeriques", "01net", "frandroid",
        "journal du geek", "siecle digital", "zdnet", "le monde informatique", "clubic", "presse-citron", "boursorama",
        "zonebourse", "investir", "le revenu", "reuters", "afp", "euronews", "l'opinion", "marianne", "alternatives economiques",
        "radio france", "franceinfo tv", "lci", "c news", "arte", "konbini", "usbek & rica", "korii", "maddyness",
        "journal du net", "le temps", "rts", "rtbf", "le soir", "la presse"
    ]

    static func trusted(_ source: String) -> Bool {
        let name = source.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr"))
            .replacingOccurrences(of: "’", with: "'")
        return newsrooms.contains { name == $0 || name.hasPrefix($0 + " ") || name.hasPrefix($0 + ".") || name.hasPrefix($0) && $0.count >= 5 }
    }

    /// Last news about a company (Google Actualités, three days).
    static func articles(about company: Company) async -> [Article] {
        var components = URLComponents(string: "https://news.google.com/rss/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: company.query + " when:3d"),
            URLQueryItem(name: "hl", value: "fr"),
            URLQueryItem(name: "gl", value: "FR"),
            URLQueryItem(name: "ceid", value: "FR:fr")
        ]
        guard let url = components?.url else { return [] }
        let feed = Feed(name: "Google Actualités", url: url, google: true, trusted: company.trusted)
        return tidy(await articles(of: feed), maxAge: 4 * 86400)
    }

    /// Words that mark adverts and price pages rather than news.
    private static let noise = ["code promo", "bon plan", "black friday", "cours action", "cotation", "soldes",
                                "meilleur prix", "à prix", "€ seulement", "promotion", "offre spéciale", "horoscope",
                                "casino", "kyc", "bonus sans", "machine à sous", "paris sportifs", "convertir", " en eur |",
                                "top 5", "top 10 des", "meilleurs sites", "code bonus"]

    static func tidy(_ list: [Article], maxAge: TimeInterval) -> [Article] {
        let limit = Date.now.addingTimeInterval(-maxAge)
        var seen = Set<String>()
        var out: [Article] = []
        for a in list.sorted(by: { $0.date > $1.date }) where a.date >= limit && a.date <= .now.addingTimeInterval(3600) {
            let lower = a.title.lowercased()
            guard !noise.contains(where: { lower.contains($0) }) else { continue }
            let key = Clean.words(a.title).sorted().joined(separator: " ")
            guard !key.isEmpty, seen.insert(key).inserted, seen.insert(a.id).inserted else { continue }
            out.append(a)
        }
        return out
    }

    // MARK: Stories

    /// Groups articles that tell the same event (several newspapers, close titles). The most covered first.
    static func stories(_ articles: [Article]) -> [Story] {
        var groups: [(words: Set<String>, items: [Article])] = []
        for a in articles.sorted(by: { $0.date > $1.date }) {
            let w = Clean.words(a.title)
            if let i = groups.firstIndex(where: { same(w, $0.words) }) {
                groups[i].items.append(a)
                groups[i].words.formUnion(w)
            } else {
                groups.append((w, [a]))
            }
        }
        return groups.map { Story(articles: $0.items) }
            .sorted { lhs, rhs in
                let l = lhs.sources.count, r = rhs.sources.count
                return l != r ? l > r : lhs.newest > rhs.newest
            }
    }

    private static func same(_ a: Set<String>, _ b: Set<String>) -> Bool {
        let common = a.intersection(b).count
        let smaller = Double(max(1, min(a.count, b.count)))
        if common >= 4 { return true }
        if common == 3 { return Double(common) / smaller >= 0.4 }
        if common == 2 { return smaller <= 4 && Double(common) / smaller >= 0.5 }
        return false
    }

    // MARK: Markets

    /// Price now, close of the day before and the curve of the day (Yahoo Finance, a few minutes late).
    static func quote(_ symbol: String) async -> Quote? {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: ".-="))) ?? symbol
        guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?range=1d&interval=15m"),
              let data = await fetch(url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let chart = json["chart"] as? [String: Any],
              let result = (chart["result"] as? [[String: Any]])?.first,
              let meta = result["meta"] as? [String: Any],
              let price = meta["regularMarketPrice"] as? Double else { return nil }
        let previous = (meta["chartPreviousClose"] as? Double) ?? (meta["previousClose"] as? Double) ?? price
        let time = (meta["regularMarketTime"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? .now
        var points: [Double] = []
        if let indicators = result["indicators"] as? [String: Any],
           let q = (indicators["quote"] as? [[String: Any]])?.first,
           let closes = q["close"] as? [Any] {
            points = closes.compactMap { $0 as? Double }
        }
        return Quote(symbol: symbol, price: price, previous: previous, currency: meta["currency"] as? String ?? "",
                     time: time, points: points)
    }

    static func quotes(_ symbols: [String]) async -> [String: Quote] {
        await withTaskGroup(of: Quote?.self) { group in
            for s in symbols { group.addTask { await quote(s) } }
            var out: [String: Quote] = [:]
            for await q in group { if let q { out[q.symbol] = q } }
            return out
        }
    }

    // MARK: Ce jour-là

    /// Selected events of this day in history (Wikipédia en français).
    static func onThisDay(_ date: Date = .now) async -> [HistoryEvent] {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        let path = String(format: "%02d/%02d", c.month ?? 1, c.day ?? 1)
        guard let url = URL(string: "https://fr.wikipedia.org/api/rest_v1/feed/onthisday/selected/\(path)"),
              let data = await fetch(url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let selected = json["selected"] as? [[String: Any]] else { return [] }
        return selected.compactMap { item in
            guard let year = item["year"] as? Int, let text = item["text"] as? String else { return nil }
            let page = (item["pages"] as? [[String: Any]])?.first
                .flatMap { ($0["content_urls"] as? [String: Any])?["mobile"] as? [String: Any] }
                .flatMap { $0["page"] as? String }
                .flatMap(URL.init(string:))
            return HistoryEvent(year: year, text: text.prefix(1).uppercased() + text.dropFirst(), page: page)
        }
        .sorted { $0.year > $1.year }
    }
}

// MARK: - RSS

/// Reads RSS 2.0 (newspapers and Google Actualités).
final class RSS: NSObject, XMLParserDelegate {
    private struct Item {
        var title = "", link = "", description = "", date = "", image = "", source = ""
    }

    private var items: [Item] = []
    private var current: Item?
    private var text = ""

    static func parse(_ data: Data, defaultSource: String, google: Bool) -> [Article] {
        let reader = RSS()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.items.compactMap { item in
            guard let link = URL(string: item.link.trimmingCharacters(in: .whitespacesAndNewlines)), link.scheme != nil else { return nil }
            var title = Clean.text(item.title)
            var source = defaultSource
            if google {
                let real = Clean.text(item.source)
                if !real.isEmpty {
                    source = real
                    if title.hasSuffix(" - " + real) { title = String(title.dropLast(real.count + 3)) }
                }
            }
            guard !title.isEmpty else { return nil }
            var summary = Clean.text(item.description)
            // Google repeats the title and the source in the summary: nothing to learn there.
            if google || summary.hasPrefix(title) { summary = "" }
            return Article(title: title, summary: summary, link: link, source: source,
                           date: date(item.date) ?? .now, image: URL(string: item.image))
        }
    }

    private static func date(_ raw: String) -> Date? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz",
                       "EEE, d MMM yyyy HH:mm:ss zzz", "yyyy-MM-dd'T'HH:mm:ssZ"] {
            formatter.dateFormat = format
            if let d = formatter.date(from: value) { return d }
        }
        return ISO8601DateFormatter().date(from: value)
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        if name == "item" { current = Item() }
        text = ""
        guard current != nil else { return }
        if name == "enclosure", let url = attributes["url"], (attributes["type"] ?? "image").hasPrefix("image") {
            if current?.image.isEmpty == true { current?.image = url }
        }
        if name == "media:content" || name == "media:thumbnail" || name == "content", let url = attributes["url"],
           (attributes["medium"] ?? attributes["type"] ?? "image").hasPrefix("image") {
            if current?.image.isEmpty == true { current?.image = url }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        text += String(decoding: block, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard current != nil else { return }
        switch name {
        case "title": current?.title = text
        case "link": current?.link = text
        case "description": current?.description = text
        case "pubDate", "dc:date": if current?.date.isEmpty == true { current?.date = text }
        case "source": current?.source = text
        case "item":
            if let item = current { items.append(item) }
            current = nil
        default: break
        }
        text = ""
    }
}
