import SafariServices
import SwiftUI

enum Tint {
    static let ink = Color(red: 0.05, green: 0.05, blue: 0.08)
    static let muted = Color(red: 0.42, green: 0.43, blue: 0.48)
    static let line = Color(red: 0.91, green: 0.91, blue: 0.93)
    static let card = Color(red: 0.96, green: 0.965, blue: 0.975)
    static let accent = Color(red: 0.23, green: 0.36, blue: 1.0)
    static let soft = Color(red: 0.92, green: 0.94, blue: 1.0)
    static let up = Color(red: 0.0, green: 0.58, blue: 0.33)
    static let down = Color(red: 0.85, green: 0.2, blue: 0.2)
}

// MARK: - Pieces

struct SectionTitle: View {
    let title: String
    var detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Tint.ink)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Tint.muted)
            }
        }
        .padding(.top, 8)
    }
}

/// One article: newspaper and time, title, a line of summary, the photo.
struct ArticleRow: View {
    let article: Article
    var count = 1

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(article.source)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Tint.accent)
                    Text("·").foregroundStyle(Tint.muted)
                    Text(article.date.ago)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Tint.muted)
                    if count > 1 {
                        Text("\(count) journaux")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Tint.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Tint.soft, in: Capsule())
                    }
                }
                .lineLimit(1)
                Text(article.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Tint.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(4)
                if !article.summary.isEmpty {
                    Text(article.summary)
                        .font(.system(size: 13))
                        .foregroundStyle(Tint.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
            if let image = article.image {
                AsyncImage(url: image) { phase in
                    if let picture = phase.image {
                        picture.resizable().scaledToFill()
                    } else {
                        Tint.card
                    }
                }
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// A list of stories that open the article page.
struct StoryList: View {
    let stories: [Story]
    var limit = 40

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(stories.prefix(limit).enumerated()), id: \.element.id) { index, story in
                NavigationLink(value: story.lead) {
                    ArticleRow(article: story.lead, count: story.sources.count)
                }
                .buttonStyle(.plain)
                if index < min(limit, stories.count) - 1 { Divider().overlay(Tint.line) }
            }
        }
    }
}

struct Empty: View {
    let loading: Bool
    var text = "Pas d'article pour l'instant. Tire vers le bas pour recharger."

    var body: some View {
        HStack(spacing: 10) {
            if loading { ProgressView() }
            Text(loading ? "Chargement des dernières infos…" : text)
                .font(.system(size: 14))
                .foregroundStyle(Tint.muted)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 30)
    }
}

/// Settings button, top right of every tab.
struct SettingsButton: View {
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Image(systemName: "gearshape")
                .foregroundStyle(Tint.ink)
        }
        .accessibilityLabel("Réglages")
        .sheet(isPresented: $open) { SettingsView() }
    }
}

// MARK: - Text written by Claude

/// Light reading of what Claude writes: paragraphs, « - » lists, **gras**, « ### » titles.
struct Written: View {
    let text: String
    var size: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if line.hasPrefix("#") {
                    Text(Self.inline(line.trimmingCharacters(in: CharacterSet(charactersIn: "# "))))
                        .font(.system(size: size + 1, weight: .bold))
                        .padding(.top, 4)
                } else if line.hasPrefix("- ") || line.hasPrefix("• ") || line.hasPrefix("* ") {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(Tint.accent).frame(width: 5, height: 5).offset(y: -2)
                        Text(Self.inline(String(line.dropFirst(2))))
                            .font(.system(size: size))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(Self.inline(line))
                        .font(.system(size: size))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .foregroundStyle(Tint.ink)
        .textSelection(.enabled)
    }

    private var lines: [String] {
        text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

// MARK: - Safari

/// The page in Safari, inside the app, opened directly in reading mode when the site allows it
/// (the whole text, without ads or menus).
struct SafariView: UIViewControllerRepresentable {
    let url: URL
    var reader = true

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let configuration = SFSafariViewController.Configuration()
        configuration.entersReaderIfAvailable = reader
        let controller = SFSafariViewController(url: url, configuration: configuration)
        controller.preferredControlTintColor = UIColor(Tint.accent)
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
