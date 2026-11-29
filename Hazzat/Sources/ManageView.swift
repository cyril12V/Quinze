import SwiftUI
import PhotosUI

struct SongRef: Identifiable {
    let id: UUID
}

/// Everything about one chant: name, period and part, the sheets (add many, reorder, remove), the words.
/// Every change is saved at once.
struct SongEditor: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let songID: UUID
    @State private var draft = Song(title: "")
    @State private var periodID = UUID()
    @State private var loaded = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var scanning = false
    @State private var writing: TextDraft?
    @FocusState private var naming: Bool
    /// The name when the screen opened (or after taking another chant's): the list shows once it is changed.
    @State private var startTitle = ""
    @State private var adopted: String?

    var body: some View {
        let showList = naming || Library.titleKey(draft.title) != Library.titleKey(startTitle)
        let suggestions = showList ? library.suggestions(for: draft.title, excluding: songID, limit: 8) : []
        NavigationStack {
            Form {
                Section {
                    TextField("Nom du chant", text: $draft.title)
                        .focused($naming)
                        .submitLabel(.done)
                        .autocorrectionDisabled()
                        .onSubmit { startTitle = draft.title }
                    ForEach(suggestions) { suggestion in
                        Button { adopt(suggestion) } label: { SuggestionRow(suggestion: suggestion) }
                            .buttonStyle(.plain)
                    }
                } header: {
                    Text("Nom")
                } footer: {
                    if !suggestions.isEmpty {
                        Text("Déjà dans tes chants : touche-en un pour reprendre son nom, ses feuilles et ses textes. Les deux chants restent liés.")
                    } else if let adopted {
                        Text(adopted)
                    }
                }
                Section {
                    Picker("Période", selection: $periodID) {
                        ForEach(library.periods) { Text($0.name).tag($0.id) }
                    }
                    HStack {
                        TextField("Partie (ex. Messe, Franco)", text: $draft.section)
                        let names = library.period(periodID)?.sectionNames ?? []
                        if !names.isEmpty {
                            Menu {
                                Button("Aucune") { draft.section = "" }
                                ForEach(names, id: \.self) { name in Button(name) { draft.section = name } }
                            } label: {
                                Image(systemName: "list.bullet")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(Palette.iconOn)
                            }
                            .accessibilityLabel("Choisir une partie existante")
                        }
                    }
                } header: {
                    Text("Rangement")
                } footer: {
                    Text("Un chant changé de période va à la fin de cette période.")
                }
                Section {
                    ForEach(Array(draft.images.enumerated()), id: \.element) { index, name in
                        HStack(spacing: 14) {
                            if let image = Images.image(name, maxPixel: 240) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 56, height: 72, alignment: .top)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            Text("Feuille \(index + 1)")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                        }
                    }
                    .onMove { draft.images.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { offsets in
                        draft.images.remove(atOffsets: offsets)
                    }
                    let addTitle = importing ? "Ajout en cours…" : "Ajouter des photos (plusieurs d'un coup)"
                    PhotosPicker(selection: $picked, maxSelectionCount: 30, selectionBehavior: .ordered, matching: .images) {
                        Label(addTitle, systemImage: "photo.on.rectangle")
                            .foregroundStyle(Palette.ink)
                    }
                    .disabled(importing)
                    if DocumentScanner.isAvailable {
                        Button { scanning = true } label: {
                            Label("Scanner des feuilles", systemImage: "doc.viewfinder")
                                .foregroundStyle(Palette.ink)
                        }
                    }
                } header: {
                    Text("Feuilles de hazzat")
                } footer: {
                    Text("Elles s'affichent dans cet ordre et défilent de gauche à droite. « Modifier » en haut pour changer l'ordre ; glisse vers la gauche pour en retirer une.")
                }
                Section {
                    ForEach(draft.texts) { text in
                        Button { writing = TextDraft(songID: songID, text: text, isNew: false) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(text.language.label)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Palette.ink)
                                Text(text.body)
                                    .font(Typo.text(text.language, size: 13))
                                    .foregroundStyle(Palette.muted)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .onMove { draft.texts.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { draft.texts.remove(atOffsets: $0) }
                    Menu {
                        ForEach(TextLanguage.allCases, id: \.self) { language in
                            Button(language.label) {
                                writing = TextDraft(songID: songID, text: SongText(language: language), isNew: true)
                            }
                        }
                    } label: {
                        Label("Ajouter un texte (copte, franco, arabe, français)", systemImage: "text.alignleft")
                            .foregroundStyle(Palette.ink)
                    }
                } header: {
                    Text("Textes")
                } footer: {
                    Text("Autant de textes que tu veux. Ils s'affichent en onglets sur la page du chant.")
                }
                linksSection
                Section {
                    Toggle("Dans mes favoris", isOn: $draft.favorite)
                        .tint(Palette.accent)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle("Modifier le chant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton().foregroundStyle(Palette.ink)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("OK") { dismiss() }
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Palette.accent)
                }
            }
            .onAppear {
                guard !loaded, let song = library.song(songID), let pid = library.periodID(ofSong: songID) else { return }
                draft = song
                periodID = pid
                startTitle = song.title
                loaded = true
            }
            .onChange(of: draft) { _, _ in persist() }
            .onChange(of: periodID) { _, _ in persist() }
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                importing = true
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let name = library.storeImage(data) {
                            draft.images.append(name)
                        }
                    }
                    picked = []
                    importing = false
                }
            }
            .sheet(item: $writing, onDismiss: {
                // The text was saved in the library: take it back so that this screen does not overwrite it.
                if let saved = library.song(songID) { draft.texts = saved.texts }
            }) { draft in
                TextEditorSheet(songID: draft.songID, text: draft.text, isNew: draft.isNew).environment(library)
            }
            .fullScreenCover(isPresented: $scanning) {
                DocumentScanner { images in
                    scanning = false
                    draft.images += images.compactMap { library.storeImage($0) }
                }
                .ignoresSafeArea()
            }
        }
    }

    /// The same chant in other periods: linked ones receive every sheet added here.
    @ViewBuilder private var linksSection: some View {
        let linked = library.linked(to: songID)
        let namesakes = library.namesakes(of: songID)
        if !linked.isEmpty || !namesakes.isEmpty {
            Section {
                ForEach(linked) { entry in
                    Label(entry.place, systemImage: "link")
                        .foregroundStyle(Palette.ink)
                }
                if !linked.isEmpty {
                    Button("Délier ce chant", role: .destructive) {
                        library.unlink(songID)
                        refreshFromLibrary()
                    }
                }
                ForEach(namesakes) { entry in
                    Button {
                        library.link(songID, with: [entry.id])
                        refreshFromLibrary()
                    } label: {
                        Label("Lier avec \(entry.place)", systemImage: "plus.circle")
                            .foregroundStyle(Palette.ink)
                    }
                }
                if namesakes.count > 1 {
                    Button {
                        library.link(songID, with: namesakes.map(\.id))
                        refreshFromLibrary()
                    } label: {
                        Label("Lier avec les \(namesakes.count)", systemImage: "link.badge.plus")
                            .foregroundStyle(Palette.accent)
                    }
                }
            } header: {
                Text("Le même chant ailleurs")
            } footer: {
                Text(linked.isEmpty
                     ? "Chants du même nom dans d'autres périodes. Liés, ils partagent leurs feuilles : chaque feuille ajoutée à l'un va dans tous. Retirer une feuille ne la retire que d'ici."
                     : "Chaque feuille ajoutée ici va aussi dans ces chants. Retirer une feuille ne la retire que d'ici.")
            }
        }
    }

    /// Takes the name of an existing chant, the texts this one lacks, and links the two (they share their sheets).
    private func adopt(_ suggestion: Library.Suggestion) {
        let gained = library.adopt(songID, from: suggestion.source.id)
        guard let saved = library.song(songID) else { return }
        draft = saved
        startTitle = saved.title
        naming = false
        var parts: [String] = []
        if gained.sheets > 0 { parts.append(gained.sheets == 1 ? "1 feuille" : "\(gained.sheets) feuilles") }
        if gained.texts > 0 { parts.append(gained.texts == 1 ? "1 texte" : "\(gained.texts) textes") }
        let what = parts.isEmpty ? "rien de nouveau à reprendre" : parts.joined(separator: " et ") + " repris"
        adopted = "Lié avec \(suggestion.source.place) : \(what)."
    }

    /// Linking changes the sheets: take them back so that this screen does not overwrite them.
    private func refreshFromLibrary() {
        guard let saved = library.song(songID) else { return }
        draft.images = saved.images
        draft.link = saved.link
        draft.linkAsked = saved.linkAsked
    }

    private func persist() {
        guard loaded, !draft.title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        library.update(draft, in: periodID)
    }
}
