import SwiftUI

enum Palette {
    static let background = Color(red: 0.984, green: 0.965, blue: 0.925)
    static let card = Color.white
    static let ink = Color(red: 0.13, green: 0.09, blue: 0.08)
    static let muted = Color(red: 0.45, green: 0.40, blue: 0.37)
    static let accent = Color(red: 0.48, green: 0.12, blue: 0.14)
    static let gold = Color(red: 0.86, green: 0.66, blue: 0.24)
    static let good = Color(red: 0.20, green: 0.55, blue: 0.33)
    static let bad = Color(red: 0.78, green: 0.22, blue: 0.20)
    static let line = Color(red: 0.88, green: 0.84, blue: 0.77)

    /// One colour per era, from the dawn of time to the end of time.
    static func era(_ number: Int) -> Color {
        let colors: [Color] = [
            Color(red: 0.36, green: 0.47, blue: 0.62), // origines
            Color(red: 0.62, green: 0.45, blue: 0.25), // patriarches
            Color(red: 0.74, green: 0.52, blue: 0.18), // Égypte
            Color(red: 0.71, green: 0.40, blue: 0.24), // désert
            Color(red: 0.42, green: 0.52, blue: 0.26), // conquête
            Color(red: 0.33, green: 0.48, blue: 0.40), // juges
            Color(red: 0.55, green: 0.24, blue: 0.40), // rois
            Color(red: 0.45, green: 0.30, blue: 0.52), // divisé
            Color(red: 0.26, green: 0.33, blue: 0.52), // exil
            Color(red: 0.24, green: 0.48, blue: 0.55), // retour
            Color(red: 0.40, green: 0.40, blue: 0.44), // entre
            Color(red: 0.62, green: 0.16, blue: 0.18), // Jésus
            Color(red: 0.70, green: 0.36, blue: 0.16), // Église
            Color(red: 0.30, green: 0.20, blue: 0.46)  // fin
        ]
        return colors[max(0, min(colors.count - 1, number - 1))]
    }
}

enum Typo {
    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .serif) }
    static func body(_ size: CGFloat) -> Font { .system(size: size, design: .serif) }
    static let label = Font.system(size: 12, weight: .semibold)
    static let caption = Font.system(size: 13)
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .bold))
            .tracking(1)
            .foregroundStyle(Palette.muted)
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String?
    var color: Color = Palette.accent
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct SecondaryButton: View {
    let title: String
    var icon: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Palette.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.line, lineWidth: 1))
    }
}

/// « À retenir » box.
struct KeyBox: View {
    let text: String
    var size: CGFloat = 17

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("À retenir", systemImage: "star.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Palette.accent)
            Text(text)
                .font(Typo.body(size))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.gold.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(Palette.gold).frame(width: 4).padding(.vertical, 10)
        }
    }
}

/// A− / A+ for reading.
struct TextSizeButtons: View {
    @Binding var size: Double
    var color: Color = Palette.accent

    var body: some View {
        HStack(spacing: 4) {
            Button { size = max(15, size - 1) } label: {
                Text("A−").font(.system(size: 15, weight: .semibold)).frame(width: 34, height: 34)
            }
            .accessibilityLabel("Texte plus petit")
            Button { size = min(30, size + 1) } label: {
                Text("A+").font(.system(size: 18, weight: .bold)).frame(width: 34, height: 34)
            }
            .accessibilityLabel("Texte plus grand")
        }
        .foregroundStyle(color)
    }
}

/// Little round progress used in lists.
struct ScoreBadge: View {
    let score: Int?
    let passed: Bool
    let locked: Bool

    var body: some View {
        ZStack {
            if locked {
                Image(systemName: "lock.fill").font(.system(size: 13)).foregroundStyle(Palette.muted.opacity(0.6))
            } else if passed {
                Circle().fill(Palette.good)
                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
            } else {
                Circle().stroke(Palette.accent, lineWidth: 2)
                Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(Palette.accent)
            }
        }
        .frame(width: 30, height: 30)
    }
}

extension View {
    func screenBackground() -> some View {
        background(Palette.background.ignoresSafeArea())
    }
}
