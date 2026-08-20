import Foundation
import SwiftData

/// Optional per-day detail. Never leaves the device in any form —
/// see `SharedSignal` for the (much smaller) thing a partner can receive.
@Model
final class DailyLog {
    var id: UUID = UUID()
    var date: Date = Date()
    var flowRaw: String = FlowIntensity.none.rawValue
    /// Stored as raw strings so adding a symptom later is not a schema migration.
    var symptomsRaw: [String] = []
    var moodRaw: String?
    var note: String?

    var cycle: CycleRecord?

    init(date: Date, flow: FlowIntensity = .none, symptoms: [Symptom] = [], mood: Mood? = nil, note: String? = nil) {
        self.id = UUID()
        self.date = Calendar.current.startOfDay(for: date)
        self.flowRaw = flow.rawValue
        self.symptomsRaw = symptoms.map(\.rawValue)
        self.moodRaw = mood?.rawValue
        self.note = note
    }

    var flow: FlowIntensity {
        get { FlowIntensity(rawValue: flowRaw) ?? .none }
        set { flowRaw = newValue.rawValue }
    }

    var symptoms: [Symptom] {
        get { symptomsRaw.compactMap(Symptom.init(rawValue:)) }
        set { symptomsRaw = newValue.map(\.rawValue) }
    }

    var mood: Mood? {
        get { moodRaw.flatMap(Mood.init(rawValue:)) }
        set { moodRaw = newValue?.rawValue }
    }
}

enum FlowIntensity: String, CaseIterable, Codable, Identifiable {
    case none, spotting, light, medium, heavy
    var id: String { rawValue }

    var labelKey: LocalizedStringResource {
        switch self {
        case .none: "flow.none"
        case .spotting: "flow.spotting"
        case .light: "flow.light"
        case .medium: "flow.medium"
        case .heavy: "flow.heavy"
        }
    }
}

enum Symptom: String, CaseIterable, Codable, Identifiable {
    case cramps, headache, bloating, fatigue, backache, nausea, tenderness, acne
    var id: String { rawValue }
    var labelKey: LocalizedStringResource { LocalizedStringResource(stringLiteral: "symptom.\(rawValue)") }
}

enum Mood: String, CaseIterable, Codable, Identifiable {
    case calm, happy, irritable, anxious, low, energetic
    var id: String { rawValue }
    var labelKey: LocalizedStringResource { LocalizedStringResource(stringLiteral: "mood.\(rawValue)") }
}
