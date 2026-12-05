import SwiftUI

/// « Frise » : the whole Bible on one line of time, from the Creation to the end of time.
struct FriseView: View {
    @Environment(Store.self) private var store
    @State private var opened: Lesson?
    private let library = Library.shared

    private var hereID: String? {
        if case .lesson(let id) = store.nextStep { return id }
        return nil
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("La frise").font(Typo.title(32)).foregroundStyle(Palette.ink)
                        Text("Toute la Bible dans l'ordre du temps. Touche une histoire pour la lire. Avant David, les dates sont approximatives.")
                            .font(Typo.caption).foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 18)
                    ForEach(library.eras) { era in
                        eraBlock(era)
                    }
                }
                .padding(.bottom, 40)
            }
            .screenBackground()
            .overlay(alignment: .bottomTrailing) {
                if let hereID {
                    Button {
                        withAnimation { proxy.scrollTo(hereID, anchor: .center) }
                    } label: {
                        Label("Où j'en suis", systemImage: "location.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(Palette.accent, in: Capsule())
                            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                    }
                    .padding(18)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $opened) { lesson in
            NavigationStack { ReaderView(lesson: lesson) }
        }
    }

    private func eraBlock(_ era: Era) -> some View {
        let color = Palette.era(era.number)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Text("\(era.number)")
                    .font(Typo.title(17))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(color, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(era.title).font(Typo.title(22)).foregroundStyle(Palette.ink)
                    Text(era.dates).font(.system(size: 13, weight: .bold)).foregroundStyle(color)
                    Text(era.summary)
                        .font(Typo.body(15)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if library.lessons(in: era.id).isEmpty {
                        Text("Bientôt dans le parcours")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(color)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(color.opacity(0.12), in: Capsule())
                            .padding(.top, 4)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            ForEach(Array(era.items.enumerated()), id: \.offset) { _, item in
                if let id = item.lesson, let lesson = library.lesson(id) {
                    lessonNode(lesson, color: color).id(id)
                } else if let date = item.date, let text = item.text {
                    markNode(date: date, text: text, color: color)
                }
            }
            Spacer().frame(height: 16)
        }
    }

    /// The line of time on the left, with a dot for each story.
    private func rail<Dot: View>(color: Color, @ViewBuilder dot: () -> Dot) -> some View {
        ZStack {
            Rectangle().fill(color.opacity(0.35)).frame(width: 3)
            dot()
        }
        .frame(width: 36)
    }

    private func lessonNode(_ lesson: Lesson, color: Color) -> some View {
        let passed = store.isPassed(lesson.id)
        let here = lesson.id == hereID
        return Button { opened = lesson } label: {
            HStack(alignment: .center, spacing: 14) {
                rail(color: color) {
                    Circle()
                        .fill(passed ? color : Palette.background)
                        .overlay(Circle().stroke(color, lineWidth: 3))
                        .frame(width: here ? 20 : 16, height: here ? 20 : 16)
                }
                VStack(alignment: .leading, spacing: 3) {
                    if here {
                        Text("TU ES ICI").font(.system(size: 10, weight: .heavy)).tracking(1).foregroundStyle(Palette.accent)
                    }
                    Text(lesson.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("\(lesson.date) · \(lesson.ref)")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 10)
                Spacer()
                if passed {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.good)
                }
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted.opacity(0.6))
            }
            .padding(.horizontal, 20)
            .background(here ? Palette.accent.opacity(0.06) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func markNode(date: String, text: String, color: Color) -> some View {
        HStack(alignment: .center, spacing: 14) {
            rail(color: color) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(width: 10, height: 10)
                    .rotationEffect(.degrees(45))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(date).font(.system(size: 13, weight: .bold)).foregroundStyle(color)
                Text(text).font(.system(size: 14)).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 8)
            Spacer()
        }
        .padding(.horizontal, 20)
    }
}

/// A lesson to read at one's own pace, as long as one likes: the story, « À retenir », and more detail.
struct ReaderView: View {
    @Environment(\.dismiss) private var dismiss
    let lesson: Lesson
    @AppStorage("graphi.textSize") private var textSize = 19.0
    @State private var book: Book?
    private let library = Library.shared

    var body: some View {
        let era = library.era(lesson.era)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    if let era {
                        Text("Époque \(era.number) · \(era.title)".uppercased())
                            .font(.system(size: 11, weight: .bold)).tracking(1)
                            .foregroundStyle(Palette.era(era.number))
                    }
                    Text(lesson.title).font(Typo.title(textSize + 11)).foregroundStyle(Palette.ink)
                    Text("\(lesson.ref) · \(lesson.date)").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.muted)
                }
                ForEach(Array(lesson.cards.enumerated()), id: \.offset) { _, card in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.title).font(Typo.title(textSize + 2)).foregroundStyle(Palette.ink)
                        Text(card.text).font(Typo.body(textSize)).foregroundStyle(Palette.ink).lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                KeyBox(text: lesson.retenir, size: textSize)
                if !lesson.detail.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Pour aller plus loin").font(Typo.title(textSize + 2)).foregroundStyle(Palette.ink)
                        ForEach(Array(lesson.detail.enumerated()), id: \.offset) { _, paragraph in
                            Text(paragraph).font(Typo.body(textSize)).foregroundStyle(Palette.ink).lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                let books = lesson.books.compactMap { library.book($0) }
                if !books.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(books.count == 1 ? "Le livre" : "Les livres")
                        FlowLayout(spacing: 8) {
                            ForEach(books) { b in
                                Button { book = b } label: {
                                    Label(b.name, systemImage: "book.closed")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Palette.accent)
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(Palette.accent.opacity(0.08), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    if let previous = library.previous(lesson) {
                        Label("Avant : \(previous.title)", systemImage: "arrow.up")
                    }
                    if let next = library.next(lesson) {
                        Label("Après : \(next.title)", systemImage: "arrow.down")
                    }
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Palette.muted)
            }
            .padding(22)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { TextSizeButtons(size: $textSize) }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Fermer") { dismiss() }.foregroundStyle(Palette.accent)
            }
        }
        .sheet(item: $book) { b in
            NavigationStack { BookView(book: b) }
        }
    }
}
