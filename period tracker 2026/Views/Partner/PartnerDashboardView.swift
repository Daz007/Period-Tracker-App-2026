import SwiftUI

/// What the partner sees. Intentionally sparse: a countdown, a phase, and one
/// suggestion. There is no calendar, no history, no logs — the partner build
/// literally has no code path that could render them.
struct PartnerDashboardView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.l) {
                if let signal = model.receivedSignal, !signal.sharingPaused {
                    countdownCard(signal)
                    if let phase = signal.phase { phaseCard(phase) }
                    if let window = signal.fertileWindow { fertileCard(window) }
                } else {
                    emptyCard
                }
                boundariesCard
            }
            .padding(Theme.Space.m)
        }
        .background(Theme.Color.canvas)
        .navigationTitle(Text("partner.title"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refreshReceivedSignal() }
        .task { await model.refreshReceivedSignal() }
    }

    private func countdownCard(_ signal: SharedSignal) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(headline(for: signal))
                .font(Theme.Font.display)
                .minimumScaleFactor(0.7)
                .lineLimit(2)
            if let window = signal.predictionWindowDays {
                Text("partner.window \(window)")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Color.inkSoft)
            }
            Text("partner.updated \(signal.generatedAt, format: .relative(presentation: .named))")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Color.inkSoft)
        }
        .card()
    }

    private func headline(for signal: SharedSignal) -> String {
        guard let predicted = signal.predictedStartDate else {
            return String(localized: "partner.headline.noDate")
        }
        let days = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: .now),
            to: Calendar.current.startOfDay(for: predicted)
        ).day ?? 0

        switch days {
        case ..<0: return String(localized: "partner.headline.started")
        case 0: return String(localized: "partner.headline.today")
        case 1: return String(localized: "partner.headline.tomorrow")
        default: return String(localized: "partner.headline.inDays \(days)")
        }
    }

    private func phaseCard(_ phase: CyclePhase) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionHeader(titleKey: "partner.phase.title")
            Text(model.settings.discreetMode ? phase.discreetLabelKey : phase.labelKey)
                .font(Theme.Font.metric)
            Text(LocalizedStringKey("partner.suggestion.\(phase.rawValue)"))
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.inkSoft)
        }
        .card()
    }

    private func fertileCard(_ window: DateInterval) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionHeader(titleKey: "partner.fertile.title")
            Text("\(window.start, format: .dateTime.month().day()) – \(window.end, format: .dateTime.month().day())")
                .font(Theme.Font.metric)
        }
        .card()
    }

    private var emptyCard: some View {
        VStack(spacing: Theme.Space.s) {
            Image(systemName: "moon.stars")
                .font(.largeTitle)
                .foregroundStyle(Theme.Color.inkSoft)
            Text("partner.empty.title").font(Theme.Font.title)
            Text("partner.empty.body")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Color.inkSoft)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    /// Says out loud what this app will not do for the partner. It sets
    /// expectations, and it is the honest counterweight to a feature that could
    /// otherwise be used to watch someone.
    private var boundariesCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionHeader(titleKey: "partner.boundaries.title")
            ForEach(["partner.boundaries.point1", "partner.boundaries.point2", "partner.boundaries.point3"], id: \.self) { key in
                Label {
                    Text(LocalizedStringKey(key)).font(Theme.Font.caption)
                } icon: {
                    Image(systemName: "lock").foregroundStyle(Theme.Color.inkSoft)
                }
            }
        }
        .card()
    }
}
