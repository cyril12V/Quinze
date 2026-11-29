import Foundation

// MARK: - Sources (Clair/Resources/sources.json)

struct Feed: Codable, Hashable, Sendable {
    let name: String
    let url: URL
    /// Google Actualités: the real newspaper is in each item's <source>.
    var google: Bool?
    /// Keep only the well-known newspapers (Google brings everything, blogs included).
    var trusted: Bool?
}

struct Rubric: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let feeds: [Feed]
}

struct Company: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// Words searched in Google Actualités.
    let query: String
    /// Stock symbol (Yahoo), nil when the company is not listed.
    let symbol: String?
    /// What it does, in a few words.
    let about: String
    /// Keep only the well-known newsrooms (funds and gold: the others are mostly copied price pages).
    var trusted: Bool?
}

struct Market: Codable, Identifiable, Hashable, Sendable {
    let symbol: String
    let name: String
    let about: String
    var id: String { symbol }
}

struct Sources: Codable, Sendable {
    let rubrics: [Rubric]
    let companies: [Company]
    let markets: [Market]

    static let bundled: Sources = {
        guard let url = Bundle.main.url(forResource: "sources", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let sources = try? JSONDecoder().decode(Sources.self, from: data) else {
            return Sources(rubrics: [], companies: [], markets: [])
        }
        return sources
    }()

    func rubric(_ id: String) -> Rubric? { rubrics.first { $0.id == id } }
}

// MARK: - News

struct Article: Identifiable, Codable, Hashable, Sendable {
    /// The link: one article = one address.
    var id: String { link.absoluteString }
    let title: String
    let summary: String
    let link: URL
    /// The newspaper (« Le Monde », « franceinfo »…).
    let source: String
    let date: Date
    let image: URL?
}

/// Several articles about the same event, from different newspapers.
struct Story: Identifiable, Hashable, Sendable {
    let articles: [Article]
    var id: String { lead.id }
    /// The most recent article.
    var lead: Article { articles[0] }
    var sources: [String] {
        var seen: [String] = []
        for a in articles where !seen.contains(a.source) { seen.append(a.source) }
        return seen
    }
    var newest: Date { articles.map(\.date).max() ?? lead.date }
}

struct Quote: Hashable, Sendable {
    let symbol: String
    let price: Double
    /// Close of the previous day.
    let previous: Double
    let currency: String
    let time: Date
    /// Prices of the day, for the little curve.
    let points: [Double]

    var change: Double { previous == 0 ? 0 : (price - previous) / previous * 100 }
}

struct HistoryEvent: Identifiable, Hashable, Codable, Sendable {
    let year: Int
    let text: String
    let page: URL?
    var id: String { "\(year)-\(text.prefix(24))" }
}

// MARK: - Learning

struct Term: Codable, Hashable, Identifiable, Sendable {
    var mot: String
    var definition: String
    var id: String { mot.lowercased() }
}

struct Quiz: Codable, Hashable, Sendable {
    var question: String
    var choix: [String]
    var bonne: Int
    var explication: String
}

/// « Explique-moi » : an article told simply, with the words to know and a question.
struct Explanation: Codable, Hashable, Sendable {
    var enBref: String
    var pourquoi: String
    var contexte: String
    var mots: [Term]
    var aRetenir: String
    var quiz: Quiz?
}

/// A word kept in « Mes mots ».
struct SavedTerm: Codable, Hashable, Identifiable, Sendable {
    var mot: String
    var definition: String
    /// Title of the article where it was met.
    var from: String
    var date: Date
    var id: String { mot.lowercased() }
}

struct ChatMessage: Identifiable, Hashable, Sendable {
    enum Role: String, Sendable { case user, assistant }
    let id = UUID()
    var role: Role
    var text: String
    var sources: [WebSource] = []
    var searching: String?
}

struct WebSource: Hashable, Sendable, Identifiable {
    let title: String
    let url: URL
    var id: String { url.absoluteString }
}

// MARK: - Text helpers

enum Clean {
    /// Removes HTML tags and decodes entities (« &#xE9; », « &nbsp; », « &rsquo; »…).
    static func text(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "<br */?>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = entities(s)
        s = s.replacingOccurrences(of: "\u{00A0}", with: " ")
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "rsquo": "’", "lsquo": "‘",
        "ldquo": "“", "rdquo": "”", "laquo": "«", "raquo": "»", "hellip": "…", "ndash": "–", "mdash": "—",
        "eacute": "é", "egrave": "è", "ecirc": "ê", "agrave": "à", "acirc": "â", "ccedil": "ç", "ocirc": "ô",
        "icirc": "î", "ucirc": "û", "ugrave": "ù", "euml": "ë", "iuml": "ï", "oelig": "œ", "Eacute": "É", "euro": "€"
    ]

    static func entities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        var rest = Substring(s)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semi = after.firstIndex(of: ";"), after.distance(from: after.startIndex, to: semi) <= 10 {
                let name = String(after[..<semi])
                var decoded: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    decoded = UInt32(name.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
                } else if name.hasPrefix("#") {
                    decoded = UInt32(name.dropFirst()).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
                } else {
                    decoded = named[name]
                }
                if let decoded {
                    out += decoded
                    rest = after[after.index(after: semi)...]
                    continue
                }
            }
            out += "&"
            rest = after
        }
        out += rest
        return out
    }

    /// Simple form to compare titles: no accents, no capitals, only the meaningful words.
    static func words(_ title: String) -> Set<String> {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr"))
        let parts = folded.components(separatedBy: CharacterSet.letters.union(.decimalDigits).inverted)
        return Set(parts.filter { $0.count >= 4 && !stopWords.contains($0) && !$0.allSatisfy(\.isNumber) })
    }

    private static let stopWords: Set<String> = [
        "avec", "dans", "pour", "sans", "sous", "vers", "chez", "entre", "apres", "avant", "depuis", "pendant",
        "cette", "celui", "celle", "ceux", "leur", "leurs", "elle", "elles", "nous", "vous", "sont", "etre", "avoir",
        "fait", "faire", "plus", "moins", "tres", "tout", "tous", "toute", "toutes", "comme", "mais", "donc", "alors",
        "quoi", "quel", "quelle", "quels", "quelles", "comment", "pourquoi", "selon", "encore", "deja", "aussi",
        "direct", "video", "info", "infos", "franceinfo", "monde", "figaro", "minutes", "actualite", "ainsi", "notre",
        "votre", "contre", "veut", "peut", "doit", "va", "ont", "ete", "etait", "sera", "seront", "dont", "ceci",
        // Words of every other title in a rubric: they do not say that two articles tell the same event.
        "presidentielle", "intelligence", "artificielle", "france", "francais", "francaise", "francaises",
        "recit", "enquete", "analyse", "entretien", "tribune", "edito", "chronique", "economie", "politique"
    ]
}

extension Date {
    /// « il y a 12 min »
    var ago: String {
        formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
    }
}
