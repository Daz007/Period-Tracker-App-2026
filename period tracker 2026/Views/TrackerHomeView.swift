import SwiftUI

/// The tracker's main screen: a status card, a calendar, one primary action.
/// Everything below the fold is optional detail — the common case (log today,
/// see when the next one lands) is answered without scrolling.
struct TrackerHomeView: View {
    @Environment(AppModel.self) private var model
    @State private var visibleMonth = Date()
    @State private var logTarget: DaySelection?

    private let calendar = Calendar.current

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.l) {
                statusCard
                calendarCard
                if model.partnerLink != nil { partnerStatusCard }
            }
            .padding(Theme.Space.m)
        }
        .background(Theme.Color.canvas)
        .navigationTitle(Text("home.title"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $logTarget) { selection in
            LogDaySheet(date: selection.date)
        }
    }

    // MARK: - Status

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text(headline)
                .font(Theme.Font.display)
                .foregroundStyle(Theme.Color.ink)
                .minimumScaleFactor(0.7)
                .lineLimit(2)

            Text(subheadline)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.inkSoft)

            if let phase = model.forecast.currentPhase {
                Label {
                    Text(model.settings.discreetMode ? phase.discreetLabelKey : phase.labelKey)
                } icon: {
                    Circle().fill(Theme.Color.fertile).frame(width: 8, height: 8)
                }
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Color.inkSoft)
            }

            Button {
                logTarget = DaySelection(date: calendar.startOfDay(for: .now))
            } label: {
                Text(model.forecast.isPeriodActive ? "home.action.logToday" : "home.action.startPeriod")
                    .font(Theme.Font.body.weight(.medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .card()
    }

    private var headline: String {
        guard model.forecast.lastPeriodStart != nil else {
            return String(localized: "home.headline.empty")
        }
        if model.forecast.isPeriodActive {
            return String(localized: "home.headline.active")
        }
        guard let days = model.forecast.daysUntilNextPeriod else {
            return String(localized: "home.headline.empty")
        }
        switch days {
        case ..<0: return String(localized: "home.headline.late \(-days)")
        case 0: return String(localized: "home.headline.today")
        case 1: return String(localized: "home.headline.tomorrow")
        default: return String(localized: "home.headline.inDays \(days)")
        }
    }

    private var subheadline: String {
        guard model.forecast.lastPeriodStart != nil else {
            return String(localized: "home.sub.empty")
        }
        guard model.forecast.isConfident else {
            return String(localized: "home.sub.lowConfidence")
        }
        return String(localized: "home.sub.window \(model.forecast.averageCycleLength) \(model.forecast.variabilityDays)")
    }

    // MARK: - Partner

    private var partnerStatusCard: some View {
        NavigationLink {
            PartnerVisibilityView()
        } label: {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: model.settings.sharesAnything ? "person.2.fill" : "person.2.slash")
                    .foregroundStyle(Theme.Color.accent)
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text("home.partner.title \(model.partnerLink?.displayName ?? "")")
                        .font(Theme.Font.sectionHeader)
                        .foregroundStyle(Theme.Color.ink)
                    Text(model.settings.sharesAnything ? "home.partner.sharing" : "home.partner.nothingShared")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Color.inkSoft)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.Color.inkSoft)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    // MARK: - Calendar

    private var calendarCard: some View {
        VStack(spacing: Theme.Space.m) {
            HStack {
                Button {
                    shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel(Text("calendar.previousMonth"))

                Spacer()
                Text(visibleMonth, format: .dateTime.month(.wide).year())
                    .font(Theme.Font.title)
                Spacer()

                Button {
                    shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel(Text("calendar.nextMonth"))
            }
            .foregroundStyle(Theme.Color.ink)

            MonthGrid(
                month: visibleMonth,
                calendar: calendar,
                mark: mark(for:),
                onSelect: { day in
                    // Tap toggles the period; long-press-free detail logging
                    // lives in the sheet, reachable from the status card.
                    model.toggleDay(day)
                }
            )

            legend
        }
        .card()
    }

    private var legend: some View {
        HStack(spacing: Theme.Space.m) {
            legendItem(color: Theme.Color.flow, key: "legend.logged")
            legendItem(color: Theme.Color.flow.opacity(0.5), key: "legend.predicted")
            legendItem(color: Theme.Color.fertile, key: "legend.fertile")
            Spacer()
        }
        .font(Theme.Font.caption)
        .foregroundStyle(Theme.Color.inkSoft)
    }

    private func legendItem(color: Color, key: LocalizedStringKey) -> some View {
        HStack(spacing: Theme.Space.xs) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(key)
        }
    }

    private func shiftMonth(by delta: Int) {
        withAnimation(.easeInOut(duration: 0.2)) {
            visibleMonth = calendar.date(byAdding: .month, value: delta, to: visibleMonth) ?? visibleMonth
        }
    }

    private func mark(for day: Date) -> DayMark {
        if model.cycles.contains(where: { $0.contains(day) }) { return .logged }

        let projected = CycleEngine.projectedStarts(from: model.forecast, count: 4)
        for start in projected {
            guard let end = calendar.date(byAdding: .day, value: model.forecast.averagePeriodLength - 1, to: start) else { continue }
            if day >= start && day <= end { return .predicted }
        }
        // Fertile marks stay off in discreet mode — it is the one signal a
        // shoulder-surfer is most likely to read something into.
        if !model.settings.discreetMode, let window = model.forecast.fertileWindow, window.contains(day) {
            return .fertile
        }
        return .none
    }
}

/// Wrapper so a `Date` can drive `.sheet(item:)` without a retroactive
/// conformance on a Foundation type.
struct DaySelection: Identifiable, Hashable {
    let date: Date
    var id: Date { date }
}
