import SwiftUI
import UserNotifications

@main
struct GraphiApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(Store.shared)
                .preferredColorScheme(.light)
                .tint(Palette.accent)
        }
        .onChange(of: phase) { _, now in
            if now == .active { Reminders.reschedule() }
        }
    }
}

/// Shows the morning reminder even when the app is open.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @State private var tab = 0
    @State private var session: Session?

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { PathView(session: $session) }
                .tabItem { Label("Parcours", systemImage: "map") }
                .tag(0)
            NavigationStack { FriseView() }
                .tabItem { Label("Frise", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                .tag(1)
            NavigationStack { BooksView() }
                .tabItem { Label("Livres", systemImage: "books.vertical") }
                .tag(2)
            NavigationStack { GameView() }
                .tabItem { Label("Jeu", systemImage: "gamecontroller") }
                .tag(3)
        }
        .fullScreenCover(item: $session) { SessionView(session: $0).environment(store) }
        .sheet(isPresented: Binding(get: { !store.state.welcomed }, set: { if !$0 { store.markWelcomed() } })) {
            WelcomeView()
                .interactiveDismissDisabled()
        }
    }
}

/// First launch: how the app works, then the reminder.
struct WelcomeView: View {
    @Environment(Store.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Graphi").font(Typo.title(40)).foregroundStyle(Palette.accent).padding(.top, 30)
                Text("La Bible, livre par livre, dans l'ordre du temps.")
                    .font(Typo.title(22)).foregroundStyle(Palette.ink)
                point("map", "Le parcours", "On commence au début, la Création, et on avance histoire après histoire. Chaque leçon : l'histoire en quelques cartes, puis des questions.")
                point("checkmark.seal", "80 % pour passer", "Il faut 80 % du premier coup pour valider une leçon (90 % si tu veux, dans les réglages). Une question ratée revient jusqu'à ce qu'elle soit juste. À la fin de chaque époque, un contrôle à 90 %.")
                point("arrow.triangle.2.circlepath", "Les révisions", "Ce que tu as appris revient les jours suivants : vite si tu t'es trompé, plus tard si tu sais. C'est comme ça que ça reste.")
                point("point.topleft.down.to.point.bottomright.curvepath", "La frise et les livres", "Toute la Bible sur une ligne du temps, et une fiche pour chacun des 73 livres : de quoi il parle, quand, et où on l'entend à l'église.")
                point("gamecontroller", "Le jeu", "Des questions chronométrées pour t'entraîner, avec des points et des records.")
                PrimaryButton(title: "Commencer", icon: "arrow.right") {
                    Task {
                        await Reminders.askPermission()
                        Reminders.reschedule()
                        store.markWelcomed()
                    }
                }
                .padding(.top, 8)
            }
            .padding(24)
        }
        .screenBackground()
    }

    private func point(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 40, height: 40)
                .background(Palette.accent.opacity(0.08), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
                Text(text).font(.system(size: 15)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("graphi.textSize") private var textSize = 19.0
    @AppStorage(Reminders.enabledKey) private var reminder = true
    @AppStorage(Reminders.minutesKey) private var minutes = 8 * 60
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Pour valider une leçon", selection: Binding(get: { store.threshold }, set: { store.setThreshold($0) })) {
                        Text("80 %").tag(80)
                        Text("90 %").tag(90)
                    }
                } header: {
                    Text("Exigence")
                } footer: {
                    Text("Score à faire du premier coup. Le contrôle de fin d'époque demande toujours \(Store.examThreshold) %.")
                }
                Section {
                    Toggle("Rappel du matin", isOn: $reminder)
                        .tint(Palette.accent)
                    if reminder {
                        DatePicker("Heure", selection: Binding(
                            get: { Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date() },
                            set: {
                                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                                minutes = (parts.hour ?? 8) * 60 + (parts.minute ?? 0)
                            }), displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("Notification")
                } footer: {
                    Text("Chaque matin : la leçon du jour et le nombre de révisions qui t'attendent.")
                }
                Section("Taille du texte") {
                    HStack {
                        Text("A").font(.system(size: 14))
                        Slider(value: $textSize, in: 15...30, step: 1).tint(Palette.accent)
                        Text("A").font(.system(size: 24))
                    }
                    Text("Au commencement, Dieu créa le ciel et la terre.")
                        .font(Typo.body(textSize))
                }
                Section {
                    Button("Recommencer depuis le début", role: .destructive) { confirmReset = true }
                } footer: {
                    Text("Efface les leçons validées, les contrôles, les révisions et les records.")
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("OK") { dismiss() }.fontWeight(.bold) }
            }
            .confirmationDialog("Tout recommencer ?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Tout effacer", role: .destructive) {
                    store.reset()
                    Reminders.reschedule()
                }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Ta progression sera perdue.")
            }
            .onChange(of: reminder) { _, on in
                Task {
                    if on { await Reminders.askPermission() }
                    Reminders.reschedule()
                }
            }
            .onChange(of: minutes) { _, _ in Reminders.reschedule() }
        }
    }
}

/// The morning reminder: for the next seven days, at the chosen hour. Planned again each time the app opens and
/// after each session, so that the first one names the right lesson.
@MainActor
enum Reminders {
    nonisolated static let enabledKey = "graphi.reminder"
    nonisolated static let minutesKey = "graphi.reminderMinutes"

    static func askPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func reschedule() {
        let store = Store.shared
        let enabled = UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
        let minutes = UserDefaults.standard.object(forKey: minutesKey) as? Int ?? 8 * 60
        let library = Library.shared
        var today = "Ta leçon du jour t'attend : cinq minutes pour avancer dans la Bible."
        switch store.nextStep {
        case .lesson(let id):
            if let lesson = library.lesson(id) { today = "Aujourd'hui : \(lesson.title) (\(lesson.ref))." }
        case .exam(let id):
            if let era = library.era(id) { today = "Aujourd'hui : le contrôle de l'époque « \(era.title) »." }
        case .done:
            today = "Garde tout en tête : révisions et une partie du jeu."
        }
        let due = store.dueCount
        let reviews = due > 0 ? " \(min(due, 12)) révision\(due > 1 ? "s" : "") t'attend\(due > 1 ? "ent" : "")." : ""
        let doneToday = store.doneToday

        Task {
            let center = UNUserNotificationCenter.current()
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("graphi-morning-") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard enabled else { return }
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: Date())
            for day in 0..<7 {
                guard let date = calendar.date(byAdding: .day, value: day, to: start),
                      let fire = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: date),
                      fire > Date() else { continue }
                // Today's reminder is useless once a session is done.
                if day == 0 && doneToday { continue }
                let content = UNMutableNotificationContent()
                content.title = "Graphi"
                content.body = day <= 1 ? today + reviews : "Ta leçon du jour t'attend : cinq minutes pour avancer dans la Bible."
                content.sound = .default
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                let request = UNNotificationRequest(identifier: "graphi-morning-\(day)", content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
                try? await center.add(request)
            }
        }
    }
}
