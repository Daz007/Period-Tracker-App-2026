import Foundation

/// Pure, testable cycle math. No storage, no network, no UI — hand it records,
/// get a forecast. Keeping this free of dependencies is what makes it possible
/// to unit-test predictions and to run the exact same code when deriving the
/// (much smaller) partner signal.
enum CycleEngine {

    // Cycles outside this range are treated as data-entry noise, not signal.
    private static let plausibleCycleRange = 15...60

    static func forecast(
        from records: [CycleRecord],
        settings: UserSettings,
        calendar: Calendar = .current,
        today: Date = .now
    ) -> CycleForecast {
        let today = calendar.startOfDay(for: today)
        let sorted = records.sorted { $0.startDate < $1.startDate }
        guard let last = sorted.last else { return .empty }

        // Observed cycle lengths = gaps between consecutive period starts.
        let gaps: [Int] = zip(sorted, sorted.dropFirst()).compactMap { previous, next in
            let days = calendar.dateComponents([.day], from: previous.startDate, to: next.startDate).day ?? 0
            return plausibleCycleRange.contains(days) ? days : nil
        }
        let recentGaps = Array(gaps.suffix(6))

        let averageCycle = recentGaps.isEmpty
            ? settings.defaultCycleLength
            : Int((Double(recentGaps.reduce(0, +)) / Double(recentGaps.count)).rounded())

        // Spread of recent cycles, shown to the user as "± n days" so a
        // prediction never masquerades as a certainty.
        let variability: Int = {
            guard recentGaps.count >= 2 else { return 2 }
            let mean = Double(recentGaps.reduce(0, +)) / Double(recentGaps.count)
            let variance = recentGaps.reduce(0.0) { $0 + pow(Double($1) - mean, 2) } / Double(recentGaps.count)
            return min(max(Int(variance.squareRoot().rounded()), 1), 7)
        }()

        let completedLengths = sorted.compactMap(\.lengthInDays).filter { (1...14).contains($0) }
        let averagePeriod = completedLengths.isEmpty
            ? settings.defaultPeriodLength
            : Int((Double(completedLengths.suffix(6).reduce(0, +)) / Double(completedLengths.suffix(6).count)).rounded())

        let predictedStart = calendar.date(byAdding: .day, value: averageCycle, to: last.startDate)
        let fertileWindow = fertileWindow(before: predictedStart, calendar: calendar)

        let isActive = last.isOngoing
            && (calendar.dateComponents([.day], from: last.startDate, to: today).day ?? 0) < averagePeriod + 3

        let phase = phase(
            on: today,
            lastStart: last.startDate,
            periodLength: averagePeriod,
            predictedStart: predictedStart,
            fertileWindow: fertileWindow,
            calendar: calendar
        )

        return CycleForecast(
            lastPeriodStart: last.startDate,
            averageCycleLength: averageCycle,
            averagePeriodLength: averagePeriod,
            variabilityDays: variability,
            predictedStartDate: predictedStart,
            fertileWindow: fertileWindow,
            currentPhase: phase,
            isPeriodActive: isActive,
            sampleSize: recentGaps.count
        )
    }

    /// Ovulation is estimated at 14 days before the next expected period; the
    /// fertile window is the five days before it plus the day after.
    static func fertileWindow(before predictedStart: Date?, calendar: Calendar = .current) -> DateInterval? {
        guard let predictedStart,
              let ovulation = calendar.date(byAdding: .day, value: -14, to: predictedStart),
              let start = calendar.date(byAdding: .day, value: -5, to: ovulation),
              let end = calendar.date(byAdding: .day, value: 1, to: ovulation)
        else { return nil }
        return DateInterval(start: start, end: end)
    }

    static func phase(
        on day: Date,
        lastStart: Date,
        periodLength: Int,
        predictedStart: Date?,
        fertileWindow: DateInterval?,
        calendar: Calendar = .current
    ) -> CyclePhase? {
        let dayIndex = calendar.dateComponents([.day], from: lastStart, to: day).day ?? 0
        guard dayIndex >= 0 else { return nil }
        if dayIndex < periodLength { return .menstrual }
        if let fertileWindow, fertileWindow.contains(day) { return .ovulatory }
        if let predictedStart,
           let daysAway = calendar.dateComponents([.day], from: day, to: predictedStart).day,
           daysAway <= 5 {
            return .premenstrual
        }
        if let fertileWindow, day < fertileWindow.start { return .follicular }
        return .luteal
    }

    /// Projects the next `count` predicted period start dates, for painting the
    /// calendar beyond the current month.
    static func projectedStarts(from forecast: CycleForecast, count: Int, calendar: Calendar = .current) -> [Date] {
        guard let first = forecast.predictedStartDate else { return [] }
        return (0..<count).compactMap {
            calendar.date(byAdding: .day, value: $0 * forecast.averageCycleLength, to: first)
        }
    }

    /// Derives the partner-visible payload from a forecast, honouring every
    /// consent toggle. This is the single choke point for outbound data —
    /// if a field isn't added here, it cannot leave the device.
    static func sharedSignal(from forecast: CycleForecast, settings: UserSettings, link: PartnerLink?) -> SharedSignal {
        var signal = SharedSignal(generatedAt: .now)
        signal.sharingPaused = (link?.status == .paused)
        guard link?.status == .active || link?.status == .paused else { return signal }

        if settings.sharesUpcomingPeriod {
            signal.predictedStartDate = forecast.predictedStartDate
            signal.predictionWindowDays = forecast.variabilityDays
        }
        if settings.sharesCurrentPhase {
            signal.phase = forecast.currentPhase
        }
        if settings.sharesFertileWindow {
            signal.fertileWindow = forecast.fertileWindow
        }
        // Symptom sharing is intentionally coarse: a phase-level hint, never
        // the day-by-day log.
        if settings.sharesSymptomSummary, let phase = forecast.currentPhase {
            signal.symptomSummary = [phase.rawValue]
        }
        return signal
    }
}
