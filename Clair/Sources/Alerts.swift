import BackgroundTasks
import Foundation
import UserNotifications

/// Notifications: an alert when a big piece of news breaks, and « le point du matin » every day.
/// Without a server, the iPhone looks at the news in the background when iOS allows it (often several times
/// an hour, less when the battery is low): alerts come a few minutes after the news, not to the second.
enum Alerts {
    static let refreshID = (Bundle.main.bundleIdentifier ?? "fr.elmdigitalagency.clair") + ".refresh"

    private static var defaults: UserDefaults { .standard }

    static var bigNews: Bool {
        get { defaults.object(forKey: "alerts.big") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "alerts.big") }
    }

    static var morning: Bool {
        get { defaults.object(forKey: "alerts.morning") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "alerts.morning") }
    }

    /// Time of the morning point, in minutes after midnight (7 h 30 by default).
    static var morningMinutes: Int {
        get { defaults.object(forKey: "alerts.morningMinutes") as? Int ?? 7 * 60 + 30 }
        set { defaults.set(newValue, forKey: "alerts.morningMinutes") }
    }

    /// Alert when a line of the savings plan moves a lot in a day.
    static var planMoves: Bool {
        get { defaults.object(forKey: "alerts.plan") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "alerts.plan") }
    }

    static let maxPerDay = 4

    // MARK: Permission and planning

    @discardableResult
    static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func allowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    /// Asks iOS to wake the app in the background to look at the news (at the earliest in 15 minutes).
    static func scheduleBackground() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = .now.addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Plans the next seven mornings. The next one says the headlines of the moment when they are known.
    static func planMornings(headlines: [String] = []) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("morning-") }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard morning else { return }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        var first = true
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                  let fire = calendar.date(byAdding: .minute, value: morningMinutes, to: day), fire > .now else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Le point du matin"
            if first && !headlines.isEmpty {
                content.body = headlines.prefix(3).map { "• " + $0 }.joined(separator: "\n")
            } else {
                content.body = "Les infos du jour, expliquées simplement. Ouvre Clair pour ton point du matin."
            }
            content.sound = .default
            content.userInfo = ["morning": true]
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            let id = "morning-" + fire.formatted(.iso8601.year().month().day())
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            first = false
        }
    }

    // MARK: Background

    /// Runs when iOS wakes the app: looks at the front pages, alerts on a big piece of news, prepares the morning.
    static func runBackground() async {
        scheduleBackground()
        guard let rubric = Sources.bundled.rubric("today") else { return }
        let articles = await News.articles(of: rubric, maxAge: 30 * 3600)
        guard !articles.isEmpty else { return }
        let stories = News.stories(articles)
        if bigNews { await alert(big(stories, now: .now)) }
        if planMoves { await watchPlan() }
        await planMornings(headlines: stories.prefix(3).map(\.lead.title))
    }

    /// A story is big when it is new (first told less than eight hours ago, last less than three) and at least
    /// four newspapers tell it, or when a newspaper flags it « alerte ».
    static func big(_ stories: [Story], now: Date) -> [Story] {
        stories.filter { story in
            let first = story.articles.map(\.date).min() ?? story.newest
            let fresh = now.timeIntervalSince(story.newest) < 3 * 3600 && now.timeIntervalSince(first) < 8 * 3600
            let flagged = story.articles.contains { a in
                let t = a.title.uppercased()
                return t.hasPrefix("ALERTE") || t.hasPrefix("URGENT") || t.hasPrefix("INFO FRANCEINFO")
            }
            return fresh && (story.sources.count >= 4 || flagged)
        }
    }

    private static func alert(_ stories: [Story]) async {
        let now = Date.now
        let hour = Calendar.current.component(.hour, from: now)
        guard hour >= 7 && hour < 22 else { return }
        let dayKey = "alerts.count." + now.formatted(.iso8601.year().month().day())
        var count = defaults.integer(forKey: dayKey)
        guard count < maxPerDay else { return }
        var notified = defaults.dictionary(forKey: "alerts.notified") as? [String: Double] ?? [:]
        notified = notified.filter { now.timeIntervalSince1970 - $0.value < 3 * 86400 }
        // Only the most covered new story: never a flood of alerts.
        guard let story = stories.first(where: { s in !s.articles.contains { notified[$0.id] != nil } }) else {
            defaults.set(notified, forKey: "alerts.notified")
            return
        }
        for a in story.articles { notified[a.id] = now.timeIntervalSince1970 }
        defaults.set(notified, forKey: "alerts.notified")
        count += 1
        defaults.set(count, forKey: dayKey)

        let a = story.lead
        let content = UNMutableNotificationContent()
        content.title = story.sources.count >= 4 ? "Grosse info · \(story.sources.count) journaux en parlent" : a.source
        content.body = a.title
        content.sound = .default
        content.userInfo = ["title": a.title, "summary": a.summary, "link": a.link.absoluteString, "source": a.source,
                            "date": a.date.timeIntervalSince1970, "image": a.image?.absoluteString ?? ""]
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "big-" + a.id, content: content, trigger: nil))
    }

    /// « Solana −9 % aujourd'hui » : once per line and per trading day, only for a move of the last hours.
    static func watchPlan() async {
        let plan = SavingsPlan.load()
        let hour = Calendar.current.component(.hour, from: .now)
        guard hour >= 8 && hour < 22 else { return }
        for h in plan.holdings {
            guard let q = await News.quote(h.symbol), Date.now.timeIntervalSince(q.time) < 6 * 3600,
                  abs(q.change) >= h.kind.alertMove else { continue }
            let key = "alerts.plan.\(h.symbol).\(q.time.formatted(.iso8601.year().month().day()))"
            guard !defaults.bool(forKey: key) else { continue }
            defaults.set(true, forKey: key)
            let content = UNMutableNotificationContent()
            content.title = "\(h.name) \(q.change >= 0 ? "+" : "−")\(String(format: "%.1f", abs(q.change))) % aujourd'hui"
            content.body = "Une ligne de ton plan d'épargne bouge fort. Touche pour voir les infos qui l'expliquent."
            content.sound = .default
            content.userInfo = ["holding": h.id]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "plan-" + key, content: content, trigger: nil))
        }
    }

    /// The article a notification points to.
    static func article(from info: [AnyHashable: Any]) -> Article? {
        guard let title = info["title"] as? String, let link = (info["link"] as? String).flatMap(URL.init(string:)) else { return nil }
        return Article(title: title, summary: info["summary"] as? String ?? "", link: link,
                       source: info["source"] as? String ?? "", date: Date(timeIntervalSince1970: info["date"] as? Double ?? Date.now.timeIntervalSince1970),
                       image: (info["image"] as? String).flatMap(URL.init(string:)))
    }
}
