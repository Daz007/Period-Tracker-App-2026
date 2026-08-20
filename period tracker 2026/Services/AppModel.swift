import Foundation
import SwiftUI
import SwiftData

/// The one piece of shared state. Views read it, act on it, and stay dumb —
/// which is what keeps them cheap to restyle when the Figma files land.
@MainActor
@Observable
final class AppModel {

    private(set) var settings: UserSettings
    private(set) var forecast: CycleForecast = .empty
    private(set) var partnerLink: PartnerLink?
    /// The partner build's view of things: last decrypted signal.
    private(set) var receivedSignal: SharedSignal?

    var pendingInvite: PairingInvite?
    var isLocked: Bool = false
    var lastError: String?

    let sync: PartnerSyncing
    private let context: ModelContext

    /// `sync` is injectable: pass `MockPartnerSync()` for previews, tests,
    /// or a simulator run without an iCloud account. Passing nil resolves the
    /// default for the current build configuration.
    init(context: ModelContext, sync: PartnerSyncing? = nil) {
        self.context = context
        self.sync = sync ?? AppModel.makeDefaultSync()
        self.settings = AppModel.loadOrCreateSettings(in: context)
        self.partnerLink = try? context.fetch(FetchDescriptor<PartnerLink>()).first
        self.isLocked = settings.requiresBiometricUnlock
        refreshForecast()
    }

    /// The transport used when no explicit one is injected.
    ///
    /// `USE_MOCK_SYNC` keeps the app runnable before the CloudKit container is
    /// provisioned — `CKContainer(identifier:)` traps at launch against an
    /// unprovisioned container, so this is a hard gate, not a convenience.
    /// Remove the flag from the Debug configuration once the container exists.
    private static func makeDefaultSync() -> PartnerSyncing {
        #if USE_MOCK_SYNC
        return MockPartnerSync()
        #else
        return CloudKitPartnerSync()
        #endif
    }

    private static func loadOrCreateSettings(in context: ModelContext) -> UserSettings {
        if let existing = try? context.fetch(FetchDescriptor<UserSettings>()).first { return existing }
        let created = UserSettings()
        context.insert(created)
        return created
    }

    // MARK: - Cycle logging

    var cycles: [CycleRecord] {
        (try? context.fetch(FetchDescriptor<CycleRecord>(sortBy: [SortDescriptor(\.startDate, order: .reverse)]))) ?? []
    }

    /// Tapping a day toggles it: start a period, close the open one, or remove a
    /// mistaken entry. One gesture covers the whole common path.
    func toggleDay(_ day: Date) {
        let day = Calendar.current.startOfDay(for: day)
        guard day <= Calendar.current.startOfDay(for: .now) else { return }

        if let containing = cycles.first(where: { $0.contains(day) }) {
            if containing.startDate == day {
                context.delete(containing)
            } else {
                containing.endDate = day
                containing.updatedAt = .now
            }
        } else if let ongoing = cycles.first(where: { $0.isOngoing && $0.startDate < day }) {
            ongoing.endDate = day
            ongoing.updatedAt = .now
        } else {
            context.insert(CycleRecord(startDate: day))
        }
        persistAndSync()
    }

    func log(_ entry: DailyLog) {
        entry.cycle = cycles.first { $0.contains(entry.date) }
        context.insert(entry)
        persistAndSync()
    }

    private func persistAndSync() {
        try? context.save()
        refreshForecast()
        Task { await pushSignalToPartner() }
        Task { await NotificationService.shared.scheduleSelfReminders(for: forecast, discreet: settings.discreetMode) }
    }

    func refreshForecast() {
        forecast = CycleEngine.forecast(from: cycles, settings: settings)
    }

    // MARK: - Settings

    /// Any consent change immediately republishes (or blanks) the payload, so
    /// switching a toggle off takes effect on the partner's device now, not at
    /// the next natural sync.
    func updateSettings(_ mutate: (UserSettings) -> Void) {
        mutate(settings)
        try? context.save()
        refreshForecast()
        Task { await pushSignalToPartner() }
    }

    // MARK: - Pairing (tracker side)

    func createInvite(partnerName: String) async {
        do {
            let linkID = UUID().uuidString
            let invite = try await sync.createInvite(linkID: linkID)
            let link = PartnerLink(linkID: linkID, displayName: partnerName, status: .pending)
            context.insert(link)
            try context.save()
            partnerLink = link
            pendingInvite = invite
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Called once the partner has redeemed; in production this is driven by a
    /// CloudKit subscription on the invite record rather than a manual tap.
    func confirmPairing() {
        guard let partnerLink else { return }
        partnerLink.status = .active
        try? context.save()
        pendingInvite = nil
        Task { await pushSignalToPartner() }
    }

    func setSharingPaused(_ paused: Bool) {
        guard let partnerLink else { return }
        partnerLink.status = paused ? .paused : .active
        try? context.save()
        Task { await pushSignalToPartner() }
    }

    /// Full unlink. Remote payload deleted, subscription dropped, key destroyed.
    func unlinkPartner() async {
        guard let link = partnerLink else { return }
        try? await sync.revoke(linkID: link.linkID)
        context.delete(link)
        try? context.save()
        partnerLink = nil
        pendingInvite = nil
        await NotificationService.shared.cancelPartnerAlerts()
    }

    /// Exactly what the partner would see right now — powers the
    /// "what your partner sees" preview, so consent is never abstract.
    var outboundSignal: SharedSignal {
        CycleEngine.sharedSignal(from: forecast, settings: settings, link: partnerLink)
    }

    private func pushSignalToPartner() async {
        guard let link = partnerLink, link.status == .active || link.status == .paused else { return }
        do {
            try await sync.publish(outboundSignal, linkID: link.linkID)
            link.lastSyncedAt = .now
            try? context.save()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Pairing (partner side)

    func redeemInvite(code: String, trackerName: String) async {
        guard let secret = PairingCrypto.secret(fromHumanReadableCode: code) else {
            lastError = String(localized: "sync.error.badCode")
            return
        }
        await redeem(secret: secret, trackerName: trackerName)
    }

    func handlePairingURL(_ url: URL, trackerName: String) async {
        guard let parsed = PairingCrypto.parsePairingURL(url) else {
            lastError = String(localized: "sync.error.badCode")
            return
        }
        await redeem(secret: parsed.secret, trackerName: trackerName)
    }

    private func redeem(secret: Data, trackerName: String) async {
        do {
            let redeemed = try await sync.redeemInvite(secret: secret)
            let link = PartnerLink(linkID: redeemed.linkID, displayName: trackerName, status: .active)
            context.insert(link)
            settings.role = .partner
            try context.save()
            partnerLink = link
            try await sync.subscribeToSignals(linkID: redeemed.linkID)
            await refreshReceivedSignal()
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Call on launch, on foreground, and from the silent-push handler.
    func refreshReceivedSignal() async {
        guard let link = partnerLink, settings.role == .partner else { return }
        do {
            guard let signal = try await sync.fetchLatestSignal(linkID: link.linkID) else { return }
            receivedSignal = signal
            link.lastSyncedAt = .now
            try? context.save()
            await NotificationService.shared.schedulePartnerAlerts(
                for: signal,
                partnerName: link.displayName,
                leadTimeDays: settings.partnerLeadTimeDays,
                discreet: settings.discreetMode
            )
        } catch {
            lastError = error.localizedDescription
        }
    }
}
