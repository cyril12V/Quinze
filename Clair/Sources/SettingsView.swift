import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var keyMessage: String?
    @State private var bigNews = Alerts.bigNews
    @State private var morning = Alerts.morning
    @State private var planMoves = Alerts.planMoves
    @State private var morningTime = Calendar.current.date(bySettingHour: Alerts.morningMinutes / 60,
                                                           minute: Alerts.morningMinutes % 60, second: 0, of: .now) ?? .now
    @State private var allowed: Bool?
    @AppStorage("prof.web") private var webSearch = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if store.hasKey {
                        Label("Clé enregistrée sur cet iPhone", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Tint.up)
                        Button("Retirer la clé", role: .destructive) { store.removeKey() }
                    }
                    SecureField(store.hasKey ? "Remplacer par une nouvelle clé" : "Colle ta clé (sk-ant-…)", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Enregistrer la clé") {
                        keyMessage = store.saveKey(key) ? "Clé enregistrée." : "La clé n'a pas pu être enregistrée."
                        key = ""
                    }
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let keyMessage { Text(keyMessage).font(.footnote).foregroundStyle(Tint.muted) }
                } header: {
                    Text("Claude (explications et prof)")
                } footer: {
                    Text("La même clé que dans Quinze convient (console Claude > API Keys). Elle reste dans le trousseau de cet iPhone et n'est envoyée qu'à Anthropic. Chaque explication est facturée sur ton compte Claude ; une recherche web du prof coûte environ un centime.")
                }

                Section {
                    Toggle("Alerte quand une grosse info tombe", isOn: $bigNews)
                    Toggle("Le point du matin", isOn: $morning)
                    Toggle("Quand une ligne de mon épargne bouge fort", isOn: $planMoves)
                    if morning {
                        DatePicker("Heure", selection: $morningTime, displayedComponents: .hourAndMinute)
                    }
                    if allowed == false {
                        Button("Autoriser les notifications dans Réglages") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("Épargne : une alerte par ligne et par jour quand elle bouge d'au moins 4 % (actions, ETF) ou 8 % (cryptos). Une grosse info, c'est un sujet nouveau repris par au moins quatre journaux en quelques heures (au plus 4 alertes par jour, jamais entre 22 h et 7 h). Sans serveur, l'iPhone regarde les infos quand iOS le permet : souvent plusieurs fois par heure, moins quand la batterie est faible.")
                }
                .onChange(of: bigNews) { _, v in Alerts.bigNews = v }
                .onChange(of: planMoves) { _, v in Alerts.planMoves = v }
                .onChange(of: morning) { _, v in Alerts.morning = v; replan() }
                .onChange(of: morningTime) { _, v in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: v)
                    Alerts.morningMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 30)
                    replan()
                }

                Section {
                    Toggle("Le prof cherche sur le web", isOn: $webSearch)
                } footer: {
                    Text("Pour répondre avec les faits les plus récents et donner ses sources. La recherche web doit être autorisée pour ta clé dans la console Claude.")
                }

                Section("Sources") {
                    Text("franceinfo, Le Monde, Le Figaro, 20 Minutes, Google Actualités (France), Yahoo Finance pour les marchés (quelques minutes de retard), Wikipédia pour « Ce jour-là ». Les articles s'ouvrent sur le site du journal.")
                        .font(.footnote)
                        .foregroundStyle(Tint.muted)
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("OK") { dismiss() }.bold() }
            }
            .task {
                allowed = await Alerts.allowed()
            }
        }
    }

    private func replan() {
        Task { await Alerts.planMornings(headlines: store.stories("today").prefix(3).map(\.lead.title)) }
    }
}
