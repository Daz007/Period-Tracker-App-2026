import Foundation
import SwiftData

/// Single-row settings model. Fetched (or created) once at launch.
@Model
final class UserSettings {
    var id: UUID = UUID()
    var roleRaw: String = AppRole.tracker.rawValue

    /// User-declared defaults, used until there is enough history to learn from.
    var defaultCycleLength: Int = 28
    var defaultPeriodLength: Int = 5

    // MARK: Privacy
    /// Require Face ID / passcode on every foreground.
    var requiresBiometricUnlock: Bool = false
    /// Hide phase language and use neutral wording throughout the UI.
    var discreetMode: Bool = false

    // MARK: Partner sharing consent — all default OFF, all revocable.
    var sharesUpcomingPeriod: Bool = false
    var sharesCurrentPhase: Bool = false
    var sharesFertileWindow: Bool = false
    var sharesSymptomSummary: Bool = false
    /// How many days ahead the partner is alerted.
    var partnerLeadTimeDays: Int = 3

    init() {}

    var role: AppRole {
        get { AppRole(rawValue: roleRaw) ?? .tracker }
        set { roleRaw = newValue.rawValue }
    }

    /// Nothing is shared unless at least one consent toggle is on.
    var sharesAnything: Bool {
        sharesUpcomingPeriod || sharesCurrentPhase || sharesFertileWindow || sharesSymptomSummary
    }
}

enum AppRole: String, Codable {
    /// The person whose cycle this is.
    case tracker
    /// The paired partner — read-only, receives derived signals only.
    case partner
}
