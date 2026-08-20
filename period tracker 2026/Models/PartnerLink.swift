import Foundation
import SwiftData

/// Local metadata about an active pairing. The shared secret itself is **not**
/// here — it lives in the Keychain (see `PairingCrypto`), so a database dump,
/// a backup, or a SwiftData export never contains key material.
@Model
final class PartnerLink {
    var id: UUID = UUID()
    /// Stable identifier for the link; doubles as the CloudKit record zone name.
    var linkID: String = ""
    /// A nickname the user types locally. We never collect the partner's name,
    /// email, or phone number.
    var displayName: String = ""
    var pairedAt: Date = Date()
    var lastSyncedAt: Date?
    var statusRaw: String = LinkStatus.pending.rawValue

    init(linkID: String, displayName: String, status: LinkStatus = .pending) {
        self.id = UUID()
        self.linkID = linkID
        self.displayName = displayName
        self.pairedAt = .now
        self.statusRaw = status.rawValue
    }

    var status: LinkStatus {
        get { LinkStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }
}

enum LinkStatus: String, Codable {
    case pending      // invite created, not yet accepted
    case active
    case paused       // sharing temporarily off, link retained
    case revoked
}
