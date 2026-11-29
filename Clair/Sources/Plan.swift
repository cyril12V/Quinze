import Foundation

// MARK: - The savings plan

/// One line of the monthly savings plan (« Apple, 79 € chaque mois »).
struct Holding: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case action, etf, crypto, autre

        var label: String {
            switch self {
            case .action: return "Actions"
            case .etf: return "ETF et or"
            case .crypto: return "Cryptos"
            case .autre: return "Autres"
            }
        }

        var single: String {
            switch self {
            case .action: return "Action"
            case .etf: return "ETF"
            case .crypto: return "Crypto"
            case .autre: return "Autre"
            }
        }

        /// A move this big in one day sends an alert.
        var alertMove: Double { self == .crypto ? 8 : 4 }
    }

    var id: String = UUID().uuidString
    var name: String
    /// Yahoo Finance symbol.
    var symbol: String
    /// Euros invested each month.
    var amount: Double
    var kind: Kind
    /// Words searched in Google Actualités.
    var query: String
    /// What it is, simply.
    var about: String
}

struct SavingsPlan: Codable, Hashable, Sendable {
    var holdings: [Holding]
    /// Day of the month when the plan buys.
    var day: Int

    var total: Double { holdings.reduce(0) { $0 + $1.amount } }

    func share(_ holding: Holding) -> Double { total > 0 ? holding.amount / total * 100 : 0 }

    func share(_ kind: Holding.Kind) -> Double {
        total > 0 ? holdings.filter { $0.kind == kind }.reduce(0) { $0 + $1.amount } / total * 100 : 0
    }

    /// Next buying date.
    var next: Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var parts = calendar.dateComponents([.year, .month], from: today)
        parts.day = min(max(day, 1), 28)
        let thisMonth = calendar.date(from: parts) ?? today
        return thisMonth >= today ? thisMonth : (calendar.date(byAdding: .month, value: 1, to: thisMonth) ?? thisMonth)
    }

    /// The plan sent by Cyril on 29 November 2026 (Trade Republic, every month, next on 16 December).
    static let start = SavingsPlan(holdings: [
        Holding(name: "Apple", symbol: "AAPL", amount: 79, kind: .action, query: "Apple",
                about: "Le fabricant de l'iPhone, du Mac et de l'Apple Watch, qui gagne aussi de plus en plus avec ses services (App Store, iCloud, Apple Music)."),
        Holding(name: "Digital Realty Trust", symbol: "DLR", amount: 30, kind: .action, query: "\"Digital Realty\"",
                about: "Une société américaine propriétaire de centres de données (data centers) qu'elle loue aux géants du cloud et de l'intelligence artificielle. C'est une foncière (REIT) : elle reverse une grande partie de ses loyers en dividendes."),
        Holding(name: "Microsoft", symbol: "MSFT", amount: 30, kind: .action, query: "Microsoft",
                about: "Windows, Office, le cloud Azure, LinkedIn et la Xbox ; grand partenaire d'OpenAI dans l'intelligence artificielle."),
        Holding(name: "Bitcoin", symbol: "BTC-EUR", amount: 42, kind: .crypto, query: "bitcoin",
                about: "La première cryptomonnaie (2009), sans banque centrale, avec un nombre limité à 21 millions d'unités. Son prix varie beaucoup plus que celui des actions."),
        Holding(name: "Solana", symbol: "SOL-EUR", amount: 8, kind: .crypto, query: "Solana crypto",
                about: "Une blockchain rapide sur laquelle tournent des applications (paiements, jeux, NFT). Sa monnaie, le SOL, est plus jeune et plus risquée que le bitcoin."),
        Holding(name: "Core S&P 500 USD (Acc)", symbol: "SXR8.DE", amount: 120, kind: .etf, query: "\"S&P 500\" OR Wall Street Bourse",
                about: "Un ETF iShares qui achète d'un coup les 500 plus grandes entreprises américaines. « Acc » veut dire que les dividendes sont réinvestis automatiquement."),
        Holding(name: "Ethereum", symbol: "ETH-EUR", amount: 25, kind: .crypto, query: "Ethereum crypto",
                about: "La deuxième cryptomonnaie : une blockchain qui fait tourner des programmes (contrats intelligents). Sa monnaie s'appelle l'ether."),
        Holding(name: "Visa", symbol: "V", amount: 35, kind: .action, query: "\"Visa Inc\" OR \"action Visa\" OR \"Visa et Mastercard\" OR \"Visa Mastercard\"",
                about: "Le plus grand réseau de paiement par carte au monde : il touche une petite commission sur des milliards de paiements, sans prêter d'argent lui-même."),
        Holding(name: "Physical Gold USD (Acc)", symbol: "PPFB.DE", amount: 50, kind: .etf, query: "\"cours de l'or\" OR \"prix de l'or\" OR \"once d'or\"",
                about: "Un titre iShares adossé à de l'or physique gardé dans des coffres : il suit le prix de l'or, valeur refuge quand l'inquiétude monte.")
    ], day: 16)

    // MARK: File (also read by the background task)

    static var file: URL { URL.documentsDirectory.appendingPathComponent("plan.json") }

    static func load() -> SavingsPlan {
        guard let data = try? Data(contentsOf: file), let plan = try? JSONDecoder().decode(SavingsPlan.self, from: data) else { return start }
        return plan
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.file, options: .atomic)
    }
}

// MARK: - Prices over a year

struct PricePoint: Hashable, Sendable {
    let date: Date
    let value: Double
}

struct PriceHistory: Hashable, Sendable {
    let symbol: String
    let currency: String
    let price: Double
    let time: Date
    /// Daily closes over one year.
    let points: [PricePoint]

    /// Change since the close of the previous trading day, in %.
    var day: Double? {
        guard let last = points.last else { return nil }
        let previous: PricePoint?
        if Calendar.current.isDate(last.date, inSameDayAs: time) {
            previous = points.count >= 2 ? points[points.count - 2] : nil
        } else {
            previous = last
        }
        guard let previous, previous.value > 0 else { return nil }
        return (price / previous.value - 1) * 100
    }

    /// Change over the last `days` days, in %.
    func change(days: Int) -> Double? {
        let limit = time.addingTimeInterval(-Double(days) * 86400)
        guard let then = points.last(where: { $0.date <= limit }) ?? points.first, then.value > 0 else { return nil }
        return (price / then.value - 1) * 100
    }

    func points(days: Int) -> [PricePoint] {
        let limit = time.addingTimeInterval(-Double(days) * 86400)
        return points.filter { $0.date >= limit }
    }
}

struct SymbolHit: Identifiable, Hashable, Sendable {
    let symbol: String
    let name: String
    let kind: Holding.Kind
    let exchange: String
    var id: String { symbol }
}

extension News {
    /// One year of daily closes (Yahoo Finance).
    static func history(_ symbol: String) async -> PriceHistory? {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: ".-="))) ?? symbol
        guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?range=1y&interval=1d"),
              let data = await fetch(url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let chart = json["chart"] as? [String: Any],
              let result = (chart["result"] as? [[String: Any]])?.first,
              let meta = result["meta"] as? [String: Any],
              let price = meta["regularMarketPrice"] as? Double,
              let stamps = result["timestamp"] as? [Double],
              let quote = ((result["indicators"] as? [String: Any])?["quote"] as? [[String: Any]])?.first,
              let closes = quote["close"] as? [Any] else { return nil }
        var points: [PricePoint] = []
        for (i, stamp) in stamps.enumerated() where i < closes.count {
            if let value = closes[i] as? Double { points.append(PricePoint(date: Date(timeIntervalSince1970: stamp), value: value)) }
        }
        let time = (meta["regularMarketTime"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? .now
        return PriceHistory(symbol: symbol, currency: meta["currency"] as? String ?? "", price: price, time: time, points: points)
    }

    static func histories(_ symbols: [String]) async -> [String: PriceHistory] {
        await withTaskGroup(of: PriceHistory?.self) { group in
            for s in Set(symbols) { group.addTask { await history(s) } }
            var out: [String: PriceHistory] = [:]
            for await h in group { if let h { out[h.symbol] = h } }
            return out
        }
    }

    /// Finds a share, a fund or a crypto by its name (Yahoo Finance).
    static func search(_ text: String) async -> [SymbolHit] {
        var components = URLComponents(string: "https://query1.finance.yahoo.com/v1/finance/search")
        components?.queryItems = [URLQueryItem(name: "q", value: text), URLQueryItem(name: "quotesCount", value: "10"),
                                  URLQueryItem(name: "newsCount", value: "0"), URLQueryItem(name: "lang", value: "fr-FR")]
        guard let url = components?.url, let data = await fetch(url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let quotes = json["quotes"] as? [[String: Any]] else { return [] }
        return quotes.compactMap { q in
            guard var symbol = q["symbol"] as? String else { return nil }
            let type = q["quoteType"] as? String ?? ""
            let kind: Holding.Kind
            switch type {
            case "EQUITY": kind = .action
            case "ETF", "MUTUALFUND": kind = .etf
            case "CRYPTOCURRENCY": kind = .crypto
            default: return nil
            }
            // Cryptos in euros, like the plan.
            if kind == .crypto, symbol.hasSuffix("-USD") { symbol = String(symbol.dropLast(4)) + "-EUR" }
            let name = (q["longname"] as? String) ?? (q["shortname"] as? String) ?? symbol
            return SymbolHit(symbol: symbol, name: name.replacingOccurrences(of: " EUR", with: "").replacingOccurrences(of: " USD", with: ""),
                             kind: kind, exchange: q["exchDisp"] as? String ?? q["exchange"] as? String ?? "")
        }
    }
}
