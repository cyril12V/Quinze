import SwiftUI
import WidgetKit

// Widget de l'écran d'accueil (et de l'écran verrouillé) : la date copte, Adam ou Watos, la période
// en cours et celle qui approche. Tout se calcule à partir de la date, sans réseau ni données de l'app.

@main
struct HazzatWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HazzatToday", provider: DayProvider()) { entry in
            DayView(entry: entry)
                .containerBackground(for: .widget) { Color.white }
        }
        .configurationDisplayName("Aujourd'hui")
        .description("La date copte, Adam ou Watos, la période en cours et celle qui approche.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Timeline

struct DayEntry: TimelineEntry {
    let date: Date
    let day: LiturgicalDay
    /// After 18 h the tasbeha of the evening is already the next day's.
    let evening: Bool
}

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry { entry(at: .now) }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        completion(entry(at: .now))
    }

    /// One entry now, then at every midnight and every 18 h of the next three days.
    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let calendar = Calendar.current
        var dates: [Date] = [.now]
        let start = calendar.startOfDay(for: .now)
        for offset in 0...3 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            if let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day), evening > .now {
                dates.append(evening)
            }
            if offset > 0 { dates.append(day) }
        }
        let entries = dates.sorted().map { entry(at: $0) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func entry(at date: Date) -> DayEntry {
        DayEntry(date: date, day: LiturgicalDay(date: date),
                 evening: Calendar.current.component(.hour, from: date) >= 18)
    }
}

// MARK: - Look

private enum Ink {
    static let text = Color(red: 0.03, green: 0.03, blue: 0.03)
    static let muted = Color(red: 0.47, green: 0.47, blue: 0.47)
    static let accent = Color(red: 0.94, green: 0.27, blue: 0.09)
    static let line = Color(red: 0.94, green: 0.94, blue: 0.94)
}

private extension LiturgicalDay {
    /// The period shown as « en ce moment », or nil in ordinary time.
    var currentPeriod: String? { season == LiturgicalDay.ordinary ? nil : season }

    /// « dans 11 jours », « demain », « aujourd'hui ».
    func countdown(_ days: Int) -> String {
        switch days {
        case 0: return "aujourd'hui"
        case 1: return "demain"
        default: return "dans \(days) jours"
        }
    }

    /// « 10 déc. »
    func short(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "fr_FR")))
    }

    var weekday: String {
        date.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "fr_FR"))).capitalized
    }
}

struct DayView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DayEntry

    private var day: LiturgicalDay { entry.day }
    /// « Ce soir : Watos » when the tune changes for tonight's tasbeha.
    private var tonight: String? {
        guard let next = day.tomorrowTune else { return nil }
        return "Ce soir : " + next.rawValue
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Text("\(day.tune.rawValue) · \(day.coptic.day) \(day.coptic.monthName)")
        case .accessoryRectangular:
            rectangular
        case .systemMedium:
            medium
        default:
            small
        }
    }

    // MARK: Home screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("JOUR")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(Ink.muted)
            Text(day.tune.rawValue)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Ink.accent)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(day.coptic.formatted)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 6)
            Rectangle().fill(Ink.line).frame(height: 1)
            Spacer(minLength: 6)
            if let current = day.currentPeriod {
                Text(current)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Ink.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let next = day.next {
                Text(day.currentPeriod == nil ? next.season : "Puis \(next.season)")
                    .font(.system(size: day.currentPeriod == nil ? 13 : 11, weight: day.currentPeriod == nil ? .bold : .semibold))
                    .foregroundStyle(day.currentPeriod == nil ? Ink.text : Ink.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(day.countdown(next.days))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Ink.muted)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("JOUR")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(Ink.muted)
                Text(day.tune.rawValue)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Ink.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(day.coptic.formatted)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Ink.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(day.weekday)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Ink.muted)
                Spacer(minLength: 0)
                if let tonight {
                    Text(tonight)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Ink.text)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Ink.line, in: Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle().fill(Ink.line).frame(width: 1)

            VStack(alignment: .leading, spacing: 8) {
                block(title: "EN CE MOMENT", main: day.currentPeriod ?? "Période annuelle",
                      detail: day.fast)
                if let next = day.next {
                    block(title: "BIENTÔT", main: next.season,
                          detail: "\(day.countdown(next.days)) · \(day.short(next.start))", accent: true)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func block(title: String, main: String, detail: String?, accent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(Ink.muted)
            Text(main)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(accent ? Ink.accent : Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let detail {
                Text(detail)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Ink.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    // MARK: Lock screen

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(day.tune.rawValue) · \(day.coptic.day) \(day.coptic.monthName)")
                .font(.system(size: 15, weight: .bold))
                .widgetAccentable()
            if let current = day.currentPeriod {
                Text(current).font(.system(size: 13, weight: .medium))
            }
            if let next = day.next {
                Text("\(next.season) \(day.countdown(next.days))")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
