import Foundation
import CryptoKit

/// In-memory stand-in for `CloudKitPartnerSync`, for developing without a
/// provisioned CloudKit container.
///
/// It fakes the **transport only**. Key generation, HKDF derivation, invite
/// wrapping and AES-GCM sealing all run for real through `PairingCrypto`, and
/// keys are written to the real Keychain — so a bug in the crypto path still
/// shows up here rather than waiting for the container to come online. What is
/// replaced is the network: records live in two dictionaries on this object.
///
/// Because `AppModel` holds a single instance for the app's lifetime, an invite
/// created on the tracker screen can be redeemed on the partner screen of the
/// *same* simulator run. That is what makes the pairing flow exercisable end
/// to end on one device.
final class MockPartnerSync: PartnerSyncing {

    /// Artificial latency, so progress spinners and disabled states are
    /// actually visible during development instead of flashing past.
    var simulatedLatency: Duration = .milliseconds(400)

    /// Force the next call to fail, for exercising the error copy in the UI.
    /// Set it, drive the flow, and it clears itself after firing once.
    var nextFailure: SyncError?

    private struct StoredInvite {
        let sealedKey: Data
        let linkID: String
        let expiresAt: Date
    }

    /// Keyed by the same derived record name CloudKit would use.
    private var invites: [String: StoredInvite] = [:]
    private var envelopes: [String: Data] = [:]
    private var subscriptions: Set<String> = []

    init(seedPairedPartner: Bool = false) {
        if seedPairedPartner { seedDemoPairing() }
    }

    // MARK: - Pairing

    func createInvite(linkID: String) async throws -> PairingInvite {
        try await settle()

        // Identical to the CloudKit path: a real link key, sealed under a key
        // derived from a one-time secret that is never "uploaded".
        let secret = PairingCrypto.generateInviteSecret()
        let linkKey = PairingCrypto.generateLinkKey()
        try PairingCrypto.storeLinkKey(linkKey, linkID: linkID)

        let sealedKey = try PairingCrypto.seal(linkKey.rawData, with: PairingCrypto.wrappingKey(from: secret))
        let expiresAt = Date().addingTimeInterval(PairingCrypto.inviteLifetime)

        invites[PairingCrypto.inviteRecordName(from: secret)] = StoredInvite(
            sealedKey: sealedKey,
            linkID: linkID,
            expiresAt: expiresAt
        )
        return PairingInvite(linkID: linkID, secret: secret, expiresAt: expiresAt)
    }

    func redeemInvite(secret: Data) async throws -> RedeemedInvite {
        try await settle()

        let recordName = PairingCrypto.inviteRecordName(from: secret)
        guard let invite = invites[recordName] else { throw SyncError.inviteNotFound }

        // Expiry is enforced, so the ten-minute window is testable by pushing
        // the device clock forward rather than only in production.
        guard invite.expiresAt > .now else {
            invites[recordName] = nil
            throw SyncError.inviteExpired
        }

        let keyData = try PairingCrypto.open(invite.sealedKey, with: PairingCrypto.wrappingKey(from: secret))
        let key = SymmetricKey(data: keyData)
        try PairingCrypto.storeLinkKey(key, linkID: invite.linkID)

        invites[recordName] = nil   // one-time use, same as the real service
        return RedeemedInvite(linkID: invite.linkID, key: key)
    }

    // MARK: - Signals

    func publish(_ signal: SharedSignal, linkID: String) async throws {
        try await settle()
        guard let key = PairingCrypto.linkKey(for: linkID) else { throw SyncError.missingKey }

        // Round-trips through real AES-GCM so a sealing bug surfaces here.
        envelopes[linkID] = try PairingCrypto.seal(signal, with: key)

        // Stand in for the CloudKit silent push: anyone subscribed to this link
        // gets nudged to re-fetch, exercising the same code path the real
        // notification takes.
        if subscriptions.contains(linkID) {
            NotificationCenter.default.post(name: .partnerSignalDidChange, object: nil)
        }
    }

    func fetchLatestSignal(linkID: String) async throws -> SharedSignal? {
        try await settle()
        guard let sealed = envelopes[linkID] else { return nil }
        guard let key = PairingCrypto.linkKey(for: linkID) else { throw SyncError.missingKey }

        let signal = try PairingCrypto.open(SharedSignal.self, from: sealed, with: key)
        guard signal.version <= 1 else { throw SyncError.unsupportedVersion }
        return signal
    }

    func subscribeToSignals(linkID: String) async throws {
        try await settle()
        subscriptions.insert(linkID)
    }

    func revoke(linkID: String) async throws {
        try await settle()
        envelopes[linkID] = nil
        subscriptions.remove(linkID)
        invites = invites.filter { $0.value.linkID != linkID }
        PairingCrypto.destroyLinkKey(linkID: linkID)
    }

    // MARK: - Canned data

    /// Creates an already-active link carrying a signal three days out, so the
    /// partner dashboard and its notification schedule can be worked on
    /// without pairing first.
    ///
    /// The `linkID` is stable across launches; pair it with a `PartnerLink`
    /// row of the same id (or call `redeemInvite` normally) to see it.
    static let demoLinkID = "DEMO-LINK-0001"

    func seedDemoPairing() {
        let key = PairingCrypto.linkKey(for: Self.demoLinkID) ?? PairingCrypto.generateLinkKey()
        try? PairingCrypto.storeLinkKey(key, linkID: Self.demoLinkID)

        var signal = SharedSignal(generatedAt: .now)
        signal.predictedStartDate = Calendar.current.date(byAdding: .day, value: 3, to: .now)
        signal.predictionWindowDays = 2
        signal.phase = .premenstrual
        signal.fertileWindow = CycleEngine.fertileWindow(before: signal.predictedStartDate)
        signal.symptomSummary = [CyclePhase.premenstrual.rawValue]

        envelopes[Self.demoLinkID] = try? PairingCrypto.seal(signal, with: key)
    }

    // MARK: -

    /// Latency plus the one-shot failure injection, in one place so every
    /// method behaves consistently.
    private func settle() async throws {
        if simulatedLatency > .zero {
            try? await Task.sleep(for: simulatedLatency)
        }
        if let failure = nextFailure {
            nextFailure = nil
            throw failure
        }
    }
}
