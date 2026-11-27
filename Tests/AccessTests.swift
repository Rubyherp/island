import EventKit
import Foundation

/// What a privacy grant means, what the button does, and what happens when the
/// user takes the grant away while Island is running.
@main
struct AccessTests {
    static func main() {
        statuses()
        actions()
        revocation()
        print("PASS: privacy grants — status mapping, button per state, and data cleared on revocation")
    }

    static func statuses() {
        assert(AccessRules.state(for: .fullAccess) == .granted)
        assert(AccessRules.state(for: .notDetermined) == .notDetermined)
        assert(AccessRules.state(for: .denied) == .denied)

        // A managed Mac can forbid the grant outright.
        assert(AccessRules.state(for: .restricted) == .denied,
               "A restricted Mac reads as denied, not as a prompt it cannot show")

        // The trap: write-only looks granted in System Settings, but Island only
        // reads, so it must behave as denied rather than draw an empty panel.
        assert(AccessRules.state(for: .writeOnly) == .denied,
               "Write-only cannot be read, so it is denied for a read-only panel")

        // `.authorized` (rawValue 3) is the pre-macOS 14 name for the same value as
        // `.fullAccess`; it stays readable rather than silently falling through.
        if let legacyAuthorized = EKAuthorizationStatus(rawValue: 3) {
            assert(AccessRules.state(for: legacyAuthorized) == .granted,
                   "The deprecated authorised status is the same grant as full access")
        }
        print("PASS: every EventKit status maps to a state, and write-only counts as denied")
    }

    static func actions() {
        assert(AccessRules.action(for: .notDetermined) == .request,
               "Before the first ask the button asks")
        assert(AccessRules.action(for: .denied) == .openSettings,
               "A refusal cannot be re-prompted; the button goes to Settings")
        assert(AccessRules.action(for: .granted) == .use,
               "A grant leaves the button doing the section's own job")

        assert(AccessRules.canPrompt(.notDetermined))
        assert(!AccessRules.canPrompt(.denied), "macOS never shows a second prompt after a refusal")
        assert(!AccessRules.canPrompt(.granted))
        print("PASS: request, open Settings and use are chosen from the state, and a refusal is never re-prompted")
    }

    static func revocation() {
        assert(AccessRules.clearsData(from: .granted, to: .denied),
               "Revoking while running must drop the events it can no longer read")
        assert(AccessRules.clearsData(from: .granted, to: .notDetermined))
        assert(!AccessRules.clearsData(from: .denied, to: .denied), "No change, nothing to clear")
        assert(!AccessRules.clearsData(from: .notDetermined, to: .denied), "Nothing was loaded to clear")
        assert(!AccessRules.clearsData(from: .granted, to: .granted))

        assert(AccessRules.shouldLoad(.granted))
        assert(!AccessRules.shouldLoad(.denied) && !AccessRules.shouldLoad(.notDetermined),
               "Only a grant is worth asking the store for")
        print("PASS: only a lost grant clears data, and only a grant triggers a load")
    }
}
