import SwiftUI
import UserNotifications

@main
struct ClairApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(Store.shared)
                .environment(Router.shared)
                .preferredColorScheme(.light)
                .tint(Tint.accent)
        }
        .onChange(of: phase) { _, now in
            guard now == .active else { return }
            Alerts.scheduleBackground()
            Task {
                let store = Store.shared
                await store.refresh("today")
                await Alerts.planMornings(headlines: store.stories("today").prefix(3).map(\.lead.title))
            }
        }
        .backgroundTask(.appRefresh(Alerts.refreshID)) {
            await Alerts.runBackground()
        }
    }
}

/// Shows alerts while the app is open, and opens the article when one is touched.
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

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let article = Alerts.article(from: info)
        let morning = info["morning"] as? Bool == true
        let holdingID = info["holding"] as? String
        await MainActor.run {
            if let holdingID {
                Router.shared.tab = 2
                Router.shared.holding = Store.shared.plan.holdings.first { $0.id == holdingID }
                return
            }
            Router.shared.tab = 0
            if let article { Router.shared.opened = article }
            if morning { Router.shared.opened = nil }
        }
    }
}

struct RootView: View {
    @Environment(Router.self) private var router
    @State private var showSettings = false

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            NavigationStack { TodayView() }
                .tabItem { Label("Aujourd'hui", systemImage: "newspaper") }
                .tag(0)
            NavigationStack { FeedView() }
                .tabItem { Label("Le fil", systemImage: "rectangle.stack") }
                .tag(1)
            NavigationStack { EconomyView() }
                .tabItem { Label("Économie", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(2)
            NavigationStack { RubricView(rubricID: "politics") }
                .tabItem { Label("Politique", systemImage: "building.columns") }
                .tag(3)
            NavigationStack { TeacherView() }
                .tabItem { Label("Le prof", systemImage: "graduationcap") }
                .tag(4)
        }
        .sheet(item: $router.holding) { holding in
            NavigationStack {
                HoldingView(holding: holding)
                    .navigationDestination(for: Article.self) { ArticleView(article: $0) }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) { Button("Fermer") { router.holding = nil } }
                    }
            }
        }
        .sheet(item: $router.opened) { article in
            NavigationStack {
                ArticleView(article: article)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) { Button("Fermer") { router.opened = nil } }
                    }
            }
        }
        .task {
            if !UserDefaults.standard.bool(forKey: "asked.notifications") {
                UserDefaults.standard.set(true, forKey: "asked.notifications")
                await Alerts.askPermission()
                await Alerts.planMornings()
            }
        }
    }
}
