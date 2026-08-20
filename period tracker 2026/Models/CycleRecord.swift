import Foundation
import SwiftData

/// One menstrual period: a start date and, once it ends, an end date.
/// This is the only thing the user *must* log; everything else is optional.
///
/// CloudKit-compatible by construction: every property has a default value,
/// there are no unique constraints, and no non-optional relationships.
@Model
final class CycleRecord {
    var id: UUID = UUID()
    /// Normalized to the start of day in the user's calendar.
    var startDate: Date = Date()
    /// `nil` while the period is still in progress.
    var endDate: Date?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \DailyLog.cycle)
    var logs: [DailyLog]? = []

    init(startDate: Date, endDate: Date? = nil) {
        self.id = UUID()
        self.startDate = Calendar.current.startOfDay(for: startDate)
        self.endDate = endDate.map { Calendar.current.startOfDay(for: $0) }
        self.createdAt = .now
        self.updatedAt = .now
    }

    var isOngoing: Bool { endDate == nil }

    /// Inclusive length in days, or `nil` while ongoing.
    var lengthInDays: Int? {
        guard let endDate else { return nil }
        let days = Calendar.current.dateComponents([.day], from: startDate, to: endDate).day ?? 0
        return days + 1
    }

    func contains(_ day: Date) -> Bool {
        let day = Calendar.current.startOfDay(for: day)
        guard day >= startDate else { return false }
        guard let endDate else { return day <= Calendar.current.startOfDay(for: .now) }
        return day <= endDate
    }
}
