import Foundation

/// The *only* structure that ever crosses the network to a partner.
///
/// Note what is absent: no logs, no symptoms per day, no notes, no historical
/// cycles, no identifiers tying it to a person, no timestamps beyond what the
/// signal needs. It is a derived summary, encrypted client-side before it is
/// handed to CloudKit, and every field is nil unless the user consented to it.
struct SharedSignal: Codable, Equatable {
    /// Payload schema version, so an older partner build can refuse politely.
    var version: Int = 1
    var generatedAt: Date

    /// Predicted first day of the next period (day granularity only).
    var predictedStartDate: Date?
    /// ± days of uncertainty around `predictedStartDate`.
    var predictionWindowDays: Int?
    /// Coarse phase, never a raw date range.
    var phase: CyclePhase?
    var fertileWindow: DateInterval?
    /// At most a handful of coarse tags the user explicitly opted to share.
    var symptomSummary: [String]?

    /// Set by the tracker when they want to mute alerts without unlinking.
    var sharingPaused: Bool = false
}

enum CyclePhase: String, Codable, CaseIterable {
    case menstrual, follicular, ovulatory, luteal, premenstrual

    var labelKey: LocalizedStringResource {
        LocalizedStringResource(stringLiteral: "phase.\(rawValue)")
    }

    /// Neutral wording for discreet mode — no clinical vocabulary on screen.
    var discreetLabelKey: LocalizedStringResource {
        LocalizedStringResource(stringLiteral: "phase.discreet.\(rawValue)")
    }
}

/// What the tracker's own app computes for itself. A superset of `SharedSignal`;
/// this one never leaves the device.
struct CycleForecast: Equatable {
    var lastPeriodStart: Date?
    var averageCycleLength: Int
    var averagePeriodLength: Int
    /// How much recent cycle lengths vary — drives the ± window we show.
    var variabilityDays: Int
    var predictedStartDate: Date?
    var fertileWindow: DateInterval?
    var currentPhase: CyclePhase?
    var isPeriodActive: Bool
    /// Number of completed cycles used to compute this. Below 3 we say so.
    var sampleSize: Int

    var daysUntilNextPeriod: Int? {
        guard let predictedStartDate else { return nil }
        let today = Calendar.current.startOfDay(for: .now)
        return Calendar.current.dateComponents([.day], from: today, to: predictedStartDate).day
    }

    var isConfident: Bool { sampleSize >= 3 }

    static let empty = CycleForecast(
        lastPeriodStart: nil,
        averageCycleLength: 28,
        averagePeriodLength: 5,
        variabilityDays: 0,
        predictedStartDate: nil,
        fertileWindow: nil,
        currentPhase: nil,
        isPeriodActive: false,
        sampleSize: 0
    )
}
