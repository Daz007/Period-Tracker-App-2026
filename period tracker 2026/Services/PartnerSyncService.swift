import Foundation
import CloudKit
import CryptoKit

/// Transport for the partner link. Deliberately narrow: the rest of the app
/// talks to this protocol, so CloudKit can be swapped for Firebase (or a stub
/// in previews and tests) without touching a single view.
///
/// Every method takes or returns already-typed values; sealing happens inside,
/// so no call site can accidentally publish plaintext.
protocol PartnerSyncing {
    func createInvite(linkID: String) async throws -> PairingInvite
    func redeemInvite(secret: Data) async throws -> RedeemedInvite
    func publish(_ signal: SharedSignal, linkID: String) async throws
    func fetchLatestSignal(linkID: String) async throws -> SharedSignal?
    func subscribeToSignals(linkID: String) async throws
    func revoke(linkID: String) async throws
}

struct PairingInvite {
    let linkID: String
    let secret: Data
    let expiresAt: Date

    var humanReadableCode: String { PairingCrypto.humanReadableCode(from: secret) }
    var qrURL: URL? { PairingCrypto.pairingURL(secret: secret, linkID: linkID) }
}

struct RedeemedInvite {
    let linkID: String
    let key: SymmetricKey
}

enum SyncError: LocalizedError {
    case inviteNotFound, inviteExpired, missingKey, malformedPayload, unsupportedVersion

    var errorDescription: String? {
        switch self {
        case .inviteNotFound: String(localized: "sync.error.inviteNotFound")
        case .inviteExpired: String(localized: "sync.error.inviteExpired")
        case .missingKey: String(localized: "sync.error.missingKey")
        case .malformedPayload: String(localized: "sync.error.malformedPayload")
        case .unsupportedVersion: String(localized: "sync.error.unsupportedVersion")
        }
    }
}

/// CloudKit implementation.
///
/// Records live in the **public** database with cryptographically derived,
/// unguessable names and ciphertext-only bodies. That sounds alarming until you
/// note what it buys: no CKShare participant lookup, which would require the
/// partner's email or phone number. We would rather store an opaque blob under
/// a 128-bit name than collect an identifier that links two real people.
/// Nothing in a record is readable without the key, which never leaves the two
/// devices.
final class CloudKitPartnerSync: PartnerSyncing {

    private let container: CKContainer
    private var database: CKDatabase { container.publicCloudDatabase }

    private enum RecordType {
        static let invite = "PairingInvite"
        static let envelope = "SignalEnvelope"
    }

    private enum Field {
        static let sealedKey = "sealedKey"
        static let expiresAt = "expiresAt"
        static let linkID = "linkID"
        static let payload = "payload"
        static let updatedAt = "updatedAt"
    }

    init(containerIdentifier: String = "iCloud.Dorian.period-tracker-2026") {
        self.container = CKContainer(identifier: containerIdentifier)
    }

    // MARK: - Pairing

    func createInvite(linkID: String) async throws -> PairingInvite {
        let secret = PairingCrypto.generateInviteSecret()
        let linkKey = PairingCrypto.generateLinkKey()
        try PairingCrypto.storeLinkKey(linkKey, linkID: linkID)

        let sealedKey = try PairingCrypto.seal(linkKey.rawData, with: PairingCrypto.wrappingKey(from: secret))
        let expiry = Date().addingTimeInterval(PairingCrypto.inviteLifetime)

        let recordID = CKRecord.ID(recordName: PairingCrypto.inviteRecordName(from: secret))
        let record = CKRecord(recordType: RecordType.invite, recordID: recordID)
        record[Field.sealedKey] = sealedKey as CKRecordValue
        record[Field.expiresAt] = expiry as CKRecordValue
        record[Field.linkID] = linkID as CKRecordValue

        _ = try await database.save(record)
        return PairingInvite(linkID: linkID, secret: secret, expiresAt: expiry)
    }

    func redeemInvite(secret: Data) async throws -> RedeemedInvite {
        let recordID = CKRecord.ID(recordName: PairingCrypto.inviteRecordName(from: secret))
        let record: CKRecord
        do {
            record = try await database.record(for: recordID)
        } catch {
            throw SyncError.inviteNotFound
        }

        if let expiry = record[Field.expiresAt] as? Date, expiry < .now {
            _ = try? await database.deleteRecord(withID: recordID)
            throw SyncError.inviteExpired
        }
        guard let sealedKey = record[Field.sealedKey] as? Data,
              let linkID = record[Field.linkID] as? String else {
            throw SyncError.malformedPayload
        }

        let keyData = try PairingCrypto.open(sealedKey, with: PairingCrypto.wrappingKey(from: secret))
        let key = SymmetricKey(data: keyData)
        try PairingCrypto.storeLinkKey(key, linkID: linkID)

        // One-time use: burn the invite the moment it is redeemed.
        _ = try? await database.deleteRecord(withID: recordID)
        return RedeemedInvite(linkID: linkID, key: key)
    }

    // MARK: - Signals

    func publish(_ signal: SharedSignal, linkID: String) async throws {
        guard let key = PairingCrypto.linkKey(for: linkID) else { throw SyncError.missingKey }
        let sealed = try PairingCrypto.seal(signal, with: key)

        let recordID = CKRecord.ID(recordName: "SIG-" + linkID)
        let record = (try? await database.record(for: recordID))
            ?? CKRecord(recordType: RecordType.envelope, recordID: recordID)
        record[Field.payload] = sealed as CKRecordValue
        record[Field.linkID] = linkID as CKRecordValue
        record[Field.updatedAt] = Date() as CKRecordValue

        _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
    }

    func fetchLatestSignal(linkID: String) async throws -> SharedSignal? {
        guard let key = PairingCrypto.linkKey(for: linkID) else { throw SyncError.missingKey }
        let recordID = CKRecord.ID(recordName: "SIG-" + linkID)
        guard let record = try? await database.record(for: recordID),
              let sealed = record[Field.payload] as? Data else { return nil }

        let signal = try PairingCrypto.open(SharedSignal.self, from: sealed, with: key)
        guard signal.version <= 1 else { throw SyncError.unsupportedVersion }
        return signal
    }

    /// Silent push on change. The notification carries **no content** — the
    /// partner's device wakes, decrypts locally, and posts its own local
    /// notification. Alert text therefore never passes through APNs.
    func subscribeToSignals(linkID: String) async throws {
        let predicate = NSPredicate(format: "%K == %@", Field.linkID, linkID)
        let subscription = CKQuerySubscription(
            recordType: RecordType.envelope,
            predicate: predicate,
            subscriptionID: "signals-" + linkID,
            options: [.firesOnRecordCreation, .firesOnRecordUpdate]
        )
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        subscription.notificationInfo = info
        _ = try await database.save(subscription)
    }

    /// Unlink: delete the envelope, drop the subscription, destroy the local
    /// key. After this the remaining ciphertext is unreadable by anyone.
    func revoke(linkID: String) async throws {
        _ = try? await database.deleteRecord(withID: CKRecord.ID(recordName: "SIG-" + linkID))
        _ = try? await database.deleteSubscription(withID: "signals-" + linkID)
        PairingCrypto.destroyLinkKey(linkID: linkID)
    }
}
