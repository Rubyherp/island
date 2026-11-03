import EventKit

/// What the button beside a section (or its Settings row) should do.
enum AccessAction: Equatable {
    /// Ask macOS for the grant. Only possible while the answer is still unknown.
    case request
    /// The user said no, or a policy blocked it: the only way back is Settings.
    case openSettings
    /// Already granted — the button does the section's own job.
    case use
}

/// The rules a privacy grant follows, in one place for Calendar and Reminders.
///
/// Each service used to carry its own copy of the status mapping and the
/// refresh decisions; one copy is what stops them drifting apart.
enum AccessRules {
    /// EventKit's status in Island's terms.
    ///
    /// `writeOnly` is deliberately **denied**: it lets an app add events but not
    /// read them, which for Island means an empty panel with a switch in System
    /// Settings that looks on. `restricted` (a managed Mac) and any future status
    /// are treated the same — unreadable is unreadable.
    static func state(for status: EKAuthorizationStatus) -> AccessState {
        switch status {
        case .fullAccess: return .granted
        case .notDetermined: return .notDetermined
        case .denied, .restricted, .writeOnly: return .denied
        @unknown default: return .denied
        }
    }

    static func action(for state: AccessState) -> AccessAction {
        switch state {
        case .notDetermined: return .request
        case .denied: return .openSettings
        case .granted: return .use
        }
    }

    /// Asking again is only meaningful while the answer is unknown; once it is
    /// no, macOS will not show a prompt at all.
    static func canPrompt(_ state: AccessState) -> Bool {
        state == .notDetermined
    }

    /// A grant that was taken away must also take its data with it, or the panel
    /// keeps showing events and reminders it can no longer read.
    static func clearsData(from previous: AccessState, to current: AccessState) -> Bool {
        previous == .granted && current != .granted
    }

    /// Only a grant is worth hitting the store for.
    static func shouldLoad(_ state: AccessState) -> Bool {
        state == .granted
    }
}
