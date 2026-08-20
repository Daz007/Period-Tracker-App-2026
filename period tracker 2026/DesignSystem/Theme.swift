import SwiftUI

/// Central design tokens. Everything visual routes through here so the Figma
/// hand-off is a one-file change: swap the values, not the views.
enum Theme {

    // MARK: - Typography
    //
    // Headers use a serif face for a refined, editorial feel. Today that's the
    // system serif (New York), which ships with Dynamic Type and every locale
    // we care about. To drop in a licensed face from Figma, replace
    // `serif(_:weight:)` with `.custom("YourSerif", size:relativeTo:)` — no view
    // needs to change.
    enum Font {
        static func serif(_ style: SwiftUI.Font.TextStyle, weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            .system(style, design: .serif).weight(weight)
        }

        static var display: SwiftUI.Font { serif(.largeTitle, weight: .medium) }
        static var title: SwiftUI.Font { serif(.title2, weight: .medium) }
        static var sectionHeader: SwiftUI.Font { serif(.headline) }

        /// Body copy stays in the system sans for legibility at small sizes.
        static var body: SwiftUI.Font { .system(.body) }
        static var caption: SwiftUI.Font { .system(.caption) }
        /// Numerals that must not jitter as they count down.
        static var metric: SwiftUI.Font { .system(.title3, design: .serif).monospacedDigit() }
    }

    // MARK: - Color
    //
    // Deliberately muted. A period tracker gets opened in public; nothing here
    // should read as medical or announce itself across a room.
    enum Color {
        static let canvas = SwiftUI.Color(.systemGroupedBackground)
        static let surface = SwiftUI.Color(.secondarySystemGroupedBackground)
        static let ink = SwiftUI.Color.primary
        static let inkSoft = SwiftUI.Color.secondary
        static let accent = SwiftUI.Color("AccentColor")

        /// Cycle phase colors — low saturation, distinguishable without labels,
        /// and each paired with a shape/opacity cue for color-blind users.
        static let flow = SwiftUI.Color(red: 0.72, green: 0.33, blue: 0.38)
        static let predicted = SwiftUI.Color(red: 0.72, green: 0.33, blue: 0.38).opacity(0.35)
        static let fertile = SwiftUI.Color(red: 0.40, green: 0.55, blue: 0.52)
        static let neutral = SwiftUI.Color(.tertiarySystemFill)
    }

    // MARK: - Metrics
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 36
    }

    enum Radius {
        static let card: CGFloat = 20
        static let control: CGFloat = 12
    }
}

// MARK: - Reusable surfaces

struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Color.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }

    /// Blurs and hides content when the app is backgrounded or locked.
    func privacyShield(_ isHidden: Bool) -> some View {
        redacted(reason: isHidden ? .privacy : [])
            .blur(radius: isHidden ? 18 : 0)
            .animation(.easeOut(duration: 0.15), value: isHidden)
    }
}

/// Serif section header used across every screen.
struct SectionHeader: View {
    let titleKey: LocalizedStringKey
    var subtitleKey: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(titleKey)
                .font(Theme.Font.sectionHeader)
                .foregroundStyle(Theme.Color.ink)
            if let subtitleKey {
                Text(subtitleKey)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Color.inkSoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
