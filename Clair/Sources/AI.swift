import Foundation
import Security

/// The Anthropic API key, kept in this iPhone's Keychain only (never synced, never sent anywhere but to Anthropic).
enum Keychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "fr.elmdigitalagency.clair",
         kSecAttrAccount as String: "anthropic-api-key"]
    }

    static func key() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
              let key = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return key
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let data = clean.data(using: .utf8) else { return false }
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func remove() { SecItemDelete(query as CFDictionary) }
}

/// Claude: simple explanations of the news, the morning brief, and « le prof » (who can search the web).
struct AI: Sendable {
    static let model = "claude-haiku-5-5"
    private static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    enum Failure: LocalizedError {
        case noKey, refusedKey, network, server(String), unreadable
        var errorDescription: String? {
            switch self {
            case .noKey: return "Ajoute ta clé Claude dans les réglages (roue dentée en haut)."
            case .refusedKey: return "Claude refuse la clé : vérifie-la dans les réglages."
            case .network: return "Pas de connexion à Claude. Réessaie dans un instant."
            case .server(let message): return "Claude a répondu une erreur : \(message)"
            case .unreadable: return "La réponse de Claude n'a pas pu être lue. Réessaie."
            }
        }
    }

    let key: String

    init?() {
        guard let key = Keychain.key() else { return nil }
        self.key = key
    }

    private static var today: String {
        Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "fr_FR")))
    }

    private static let rules = """
    Règles :
    - Français simple, phrases courtes, pour un adulte curieux qui veut comprendre et apprendre. Explique chaque mot \
    difficile. Donne un exemple concret de la vie quotidienne quand c'est utile.
    - Les faits de l'événement viennent de l'article fourni (ou de tes recherches) : n'invente aucun chiffre, aucun nom, \
    aucune déclaration. Pour le contexte, utilise des connaissances générales sûres, et dis quand quelque chose a pu \
    changer depuis.
    - Politique : reste strictement neutre. Présente les positions des différents camps de façon équitable, avec leurs \
    arguments, sans donner ton avis, sans dire qui a raison ni pour qui voter.
    - Si tu ne sais pas, dis-le simplement.
    """

    // MARK: Explain an article

    func explain(_ article: Article) async throws -> Explanation {
        let system = """
        Tu es le prof de l'app Clair : tu expliques l'actualité simplement pour que l'on apprenne. \
        Nous sommes le \(Self.today).
        \(Self.rules)
        Réponds uniquement par un objet JSON, sans texte autour, de cette forme :
        {"enBref": "2 ou 3 phrases : ce qui se passe", \
        "pourquoi": "2 ou 3 phrases : pourquoi c'est important, ce que ça change concrètement", \
        "contexte": "3 à 5 phrases : d'où ça vient, qui sont les acteurs, ce qu'il faut savoir avant", \
        "mots": [{"mot": "un mot ou une notion de l'article", "definition": "sa définition simple en une ou deux phrases"}], \
        "aRetenir": "une seule phrase à retenir", \
        "quiz": {"question": "une question pour vérifier qu'on a compris", "choix": ["A", "B", "C"], "bonne": 0, \
        "explication": "pourquoi c'est la bonne réponse"}}
        Mets 2 à 4 mots. La bonne réponse du quiz est l'indice (0, 1 ou 2) du bon choix.
        """
        let user = """
        Article de \(article.source), publié \(article.date.formatted(.dateTime.day().month(.wide).hour().minute().locale(Locale(identifier: "fr_FR")))) :
        Titre : \(article.title)
        Résumé : \(article.summary.isEmpty ? "(pas de résumé : explique à partir du titre, et dis-le si c'est trop court pour être sûr)" : article.summary)
        """
        let text = try await complete(system: system, user: user, maxTokens: 1400)
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"),
              let data = String(text[start...end]).data(using: .utf8),
              var explanation = try? JSONDecoder().decode(Explanation.self, from: data) else { throw Failure.unreadable }
        if let quiz = explanation.quiz, !quiz.choix.indices.contains(quiz.bonne) { explanation.quiz = nil }
        return explanation
    }

    // MARK: Morning brief

    /// « Le point du jour » : the main stories of the moment, each explained in a few lines.
    func brief(_ stories: [Story]) async throws -> String {
        let system = """
        Tu es le prof de l'app Clair. Nous sommes le \(Self.today). Fais « le point du jour » : pour chaque sujet, \
        une ligne de titre en gras (**…**), puis 2 ou 3 phrases simples : ce qui se passe et pourquoi c'est important. \
        Termine par une ligne « **Le mot du jour** : » avec un mot de l'actualité et sa définition simple. \
        Pas d'introduction, pas de conclusion.
        \(Self.rules)
        """
        let list = stories.prefix(6).enumerated().map { i, s in
            let a = s.lead
            return "\(i + 1). \(a.title) (\(s.sources.joined(separator: ", ")), \(a.date.ago))\(a.summary.isEmpty ? "" : " — \(a.summary)")"
        }.joined(separator: "\n")
        return try await complete(system: system, user: "Les sujets les plus suivis en ce moment :\n\(list)", maxTokens: 1500)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Le prof (streaming, with web search)

    enum Event: Sendable {
        case text(String)
        case searching(String)
        case source(WebSource)
        /// Web search is not allowed for this key: the answer goes on without it.
        case noWebSearch
    }

    /// Answers the conversation as it is written (word by word). `context` is the article being read, if any.
    func teach(_ messages: [ChatMessage], context: String?, webSearch: Bool) -> AsyncThrowingStream<Event, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    do {
                        try await stream(messages, context: context, webSearch: webSearch, continuation)
                    } catch Failure.server(let message) where webSearch && message.lowercased().contains("web") {
                        continuation.yield(.noWebSearch)
                        try await stream(messages, context: context, webSearch: false, continuation)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func stream(_ messages: [ChatMessage], context: String?, webSearch: Bool,
                        _ continuation: AsyncThrowingStream<Event, Error>.Continuation) async throws {
        var system = """
        Tu es « le prof » de l'app Clair : un professeur patient qui explique l'économie, la politique, les entreprises \
        et l'actualité du monde à un adulte curieux qui veut apprendre. Nous sommes le \(Self.today).
        Réponds d'abord à la question en quelques phrases, puis, si c'est utile, une partie « **Pour aller plus loin** ». \
        Réponses courtes : un écran de téléphone. Pas de tableaux.
        \(webSearch ? "Pour tout fait récent (chiffres, déclarations, résultats, prix, décisions), cherche sur le web, cite tes sources et dis la date des faits." : "Tu n'as pas accès au web : dis-le si la question porte sur un fait très récent.")
        \(Self.rules)
        """
        if let context { system += "\n\nL'élève lit en ce moment cet article :\n\(context)" }
        var body: [String: Any] = [
            "model": Self.model,
            "max_tokens": 1500,
            "stream": true,
            "system": system,
            "messages": messages.suffix(16).filter { !$0.text.isEmpty }.map { ["role": $0.role.rawValue, "content": $0.text] }
        ]
        if webSearch {
            body["tools"] = [[
                "type": "web_search_20250305", "name": "web_search", "max_uses": 3,
                "user_location": ["type": "approximate", "country": "FR", "timezone": "Europe/Paris"]
            ]]
        }
        let request = try request(body)
        let result: (URLSession.AsyncBytes, URLResponse)
        do { result = try await URLSession.shared.bytes(for: request) } catch { throw Failure.network }
        let (bytes, response) = result
        guard let http = response as? HTTPURLResponse else { throw Failure.network }
        if http.statusCode != 200 {
            var raw = Data()
            for try await byte in bytes { raw.append(byte) }
            throw Self.failure(http.statusCode, raw)
        }
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let data = payload.data(using: .utf8),
                  let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = event["type"] as? String else { continue }
            switch type {
            case "content_block_start":
                if let block = event["content_block"] as? [String: Any], block["type"] as? String == "server_tool_use" {
                    continuation.yield(.searching(""))
                }
            case "content_block_delta":
                guard let delta = event["delta"] as? [String: Any] else { continue }
                if delta["type"] as? String == "text_delta", let text = delta["text"] as? String {
                    continuation.yield(.text(text))
                } else if delta["type"] as? String == "citations_delta", let citation = delta["citation"] as? [String: Any],
                          let link = (citation["url"] as? String).flatMap(URL.init(string:)) {
                    continuation.yield(.source(WebSource(title: citation["title"] as? String ?? link.host() ?? "Source", url: link)))
                } else if delta["type"] as? String == "input_json_delta", let part = delta["partial_json"] as? String,
                          let range = part.range(of: #""query":\s*"([^"]+)"#, options: .regularExpression) {
                    let query = part[range].replacingOccurrences(of: #""query":\s*""#, with: "", options: .regularExpression)
                    continuation.yield(.searching(query))
                }
            case "error":
                let message = (event["error"] as? [String: Any])?["message"] as? String ?? "erreur"
                throw Failure.server(message)
            default:
                continue
            }
        }
    }

    // MARK: Plumbing

    private func request(_ body: [String: Any]) throws -> URLRequest {
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private func complete(system: String, user: String, maxTokens: Int) async throws -> String {
        let request = try request([
            "model": Self.model, "max_tokens": maxTokens, "system": system,
            "messages": [["role": "user", "content": user]]
        ])
        let result: (Data, URLResponse)
        do { result = try await URLSession.shared.data(for: request) } catch { throw Failure.network }
        let (data, response) = result
        guard let http = response as? HTTPURLResponse else { throw Failure.network }
        guard http.statusCode == 200 else { throw Self.failure(http.statusCode, data) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]] else { throw Failure.unreadable }
        return content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
    }

    private static func failure(_ status: Int, _ data: Data) -> Failure {
        if status == 401 || status == 403 { return .refusedKey }
        let message = ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any])?["message"] as? String
        return .server(message ?? "code \(status)")
    }
}
