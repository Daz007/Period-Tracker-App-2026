import Foundation
import UserNotifications

/// All notifications are **local**. The tracker's device schedules its own
/// reminders; the partner's device is woken by a contentless silent push, then
/// decrypts and composes the alert itself. No human-readable text about anyone's
/// cycle is ever handed to APNs.
@MainActor
final class NotificationService {
    static let shared = NotificationService()

    private let center = UNUserNotificationCenter.current()

    private enum Identifier {
        static let partnerPrefix = "partner-heads-up-"
        static let selfPrefix = "self-reminder-"
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // MARK: - Partner alerts

    /// Rebuilds the partner's alert schedule from a freshly decrypted signal.
    /// Scheduling locally (rather than pushing at the moment of the event) means
    /// alerts still fire if the device is offline when the day arrives.
    func schedulePartnerAlerts(
        for signal: SharedSignal,
        partnerName: String,
        leadTimeDays: Int,
        discreet: Bool
    ) async {
        await cancelPartnerAlerts()
        guard !signal.sharingPaused, let predicted = signal.predictedStartDate else { return }

        // A short ramp rather than one alert: useful lead time, still quiet.
        let offsets = Set([leadTimeDays, 1, 0]).sorted(by: >)
        let calendar = Calendar.current

        for offset in offsets {
            guard let fireDay = calendar.date(byAdding: .day, value: -offset, to: predicted),
                  fireDay > .now else { continue }

            let content = UNMutableNotificationContent()
            content.title = discreet
                ? String(localized: "notification.discreet.title")
                : String(localized: "notification.partner.title \(partnerName)")
            content.body = discreet
                ? String(localized: "notification.discreet.body")
                : partnerBody(daysAway: offset, name: partnerName)
            content.sound = .default
            content.interruptionLevel = .passive
            content.threadIdentifier = "partner-cycle"

            // Late morning: present enough to act on, never a 3 a.m. buzz.
            var components = calendar.dateComponents([.year, .month, .day], from: fireDay)
            components.hour = 10
            components.minute = 0

            let request = UNNotificationRequest(
                identifier: Identifier.partnerPrefix + String(offset),
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            try? await center.add(request)
        }
    }

    private func partnerBody(daysAway: Int, name: String) -> String {
        switch daysAway {
        case 0: String(localized: "notification.partner.today")
        case 1: String(localized: "notification.partner.tomorrow")
        default: String(localized: "notification.partner.inDays \(daysAway)")
        }
    }

    func cancelPartnerAlerts() async {
        let pending = await center.pendingNotificationRequests()
        let ids = pending.map(\.identifier).filter { $0.hasPrefix(Identifier.partnerPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    // MARK: - The tracker's own reminders

    func scheduleSelfReminders(for forecast: CycleForecast, discreet: Bool) async {
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(
            withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(Identifier.selfPrefix) }
        )
        guard let predicted = forecast.predictedStartDate,
              let fireDay = Calendar.current.date(byAdding: .day, value: -2, to: predicted),
              fireDay > .now else { return }

        let content = UNMutableNotificationContent()
        content.title = discreet
            ? String(localized: "notification.discreet.title")
            : String(localized: "notification.self.title")
        content.body = discreet
            ? String(localized: "notification.discreet.body")
            : String(localized: "notification.self.body")
        content.interruptionLevel = .passive

        var components = Calendar.current.dateComponents([.year, .month, .day], from: fireDay)
        components.hour = 9

        try? await center.add(
            UNNotificationRequest(
                identifier: Identifier.selfPrefix + "upcoming",
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
        )
    }
}
