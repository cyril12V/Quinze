import SwiftUI

/// « Livres » : every book of the Bible, what it says, when, and where one hears it at church.
struct BooksView: View {
    @Environment(Store.self) private var store
    @State private var testament = "AT"
    private let library = Library.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Les livres").font(Typo.title(32)).foregroundStyle(Palette.ink)
                    Text("Les \(library.books.count) livres de la Bible de l'Église, avec ceux de la Bible grecque.")
                        .font(Typo.caption).foregroundStyle(Palette.muted)
                }
                .padding(.top, 12)
                Picker("Testament", selection: $testament) {
                    Text("Ancien Testament").tag("AT")
                    Text("Nouveau Testament").tag("NT")
                }
                .pickerStyle(.segmented)
                ForEach(library.groups.filter { $0.testament == testament }) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(group.title)
                        VStack(spacing: 0) {
                            let books = library.books(inGroup: group.id)
                            ForEach(books) { book in
                                NavigationLink(value: book) { row(book) }
                                    .buttonStyle(.plain)
                                if book.id != books.last?.id { Divider().padding(.leading, 16) }
                            }
                        }
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.line, lineWidth: 1))
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: Book.self) { BookView(book: $0) }
    }

    private func row(_ book: Book) -> some View {
        let lessons = library.lessons(forBook: book.id)
        let learned = !lessons.isEmpty && lessons.allSatisfy { store.isPassed($0.id) }
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(book.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                    if book.greek {
                        Text("grec").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Palette.gold)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Palette.gold.opacity(0.15), in: Capsule())
                    }
                }
                Text(book.phrase).font(.system(size: 13)).foregroundStyle(Palette.muted).lineLimit(2)
            }
            Spacer()
            if learned {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.good)
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted.opacity(0.6))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

struct BookView: View {
    @Environment(Store.self) private var store
    let book: Book
    @AppStorage("graphi.textSize") private var textSize = 19.0
    @State private var opened: Lesson?
    private let library = Library.shared

    var body: some View {
        let era = library.era(book.era)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text((library.group(book.group)?.title ?? book.group).uppercased())
                        .font(.system(size: 11, weight: .bold)).tracking(1)
                        .foregroundStyle(Palette.era(era?.number ?? 1))
                    Text(book.name).font(Typo.title(textSize + 11)).foregroundStyle(Palette.ink)
                    Text(book.phrase).font(Typo.body(textSize)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    fact("Chapitres", book.chapters)
                    if let era { fact("Époque", era.shortTitle) }
                }
                section("En 30 secondes", book.summary)
                section("Quand", book.when)
                section("Qui l'a écrit", book.author)
                if !book.stories.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ce qu'on y trouve").font(Typo.title(textSize)).foregroundStyle(Palette.ink)
                        ForEach(book.stories, id: \.self) { story in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Circle().fill(Palette.gold).frame(width: 6, height: 6)
                                Text(story).font(Typo.body(textSize - 1)).foregroundStyle(Palette.ink)
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "quote.opening").foregroundStyle(Palette.gold)
                    Text(book.verse.text).font(Typo.body(textSize + 1).italic()).foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(book.verse.ref).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                if let church = book.church {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("À l'église", systemImage: "building.columns")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.accent)
                        Text(church).font(Typo.body(textSize - 1)).foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if book.greek {
                    Text("Ce livre fait partie de la Bible grecque, la Septante, que l'Église orthodoxe a reçue et lit dans sa liturgie. Il n'est pas dans la Bible hébraïque, et les protestants le mettent à part.")
                        .font(.system(size: 13)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let lessons = library.lessons(forBook: book.id)
                if !lessons.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Dans le parcours")
                        ForEach(lessons) { lesson in
                            Button { opened = lesson } label: {
                                HStack {
                                    Image(systemName: store.isPassed(lesson.id) ? "checkmark.circle.fill" : "book")
                                        .foregroundStyle(store.isPassed(lesson.id) ? Palette.good : Palette.accent)
                                    Text(lesson.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Palette.muted)
                                }
                                .padding(12)
                                .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(22)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { TextSizeButtons(size: $textSize) }
        }
        .sheet(item: $opened) { lesson in
            NavigationStack { ReaderView(lesson: lesson) }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(Palette.muted)
            Text(value).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Typo.title(textSize)).foregroundStyle(Palette.ink)
            Text(text).font(Typo.body(textSize - 1)).foregroundStyle(Palette.ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
