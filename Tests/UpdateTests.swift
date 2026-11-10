import Foundation

/// Versions and release payloads: what counts as newer, and what GitHub's answer means.
@main
struct UpdateTests {
    static func main() {
        // Numbers compare as numbers, not as strings.
        assert(UpdateRules.isNewer("1.14.0", than: "1.13.9"), "1.14 is newer than 1.13.9")
        assert(UpdateRules.isNewer("1.13.10", than: "1.13.9"), "10 is newer than 9, not shorter")
        assert(!UpdateRules.isNewer("1.13.9", than: "1.13.10"))
        assert(!UpdateRules.isNewer("1.13.4", than: "1.13.4"), "The same version is not newer")
        assert(UpdateRules.isNewer("v1.14", than: "v1.13.4"), "A leading v is the tag's business, not ours")
        assert(!UpdateRules.isNewer("1.13.4 (23)", than: "1.13.4"), "A build suffix is not a version")
        assert(UpdateRules.isNewer("2.0", than: "1.99.99"))
        assert(!UpdateRules.isNewer("1.13", than: "1.13.0.1"), "A missing component counts as zero")
        print("PASS: versions compare numerically, tag prefixes and build suffixes are ignored")

        // A release is read from the payload GitHub actually sends.
        let payload: [String: Any] = [
            "tag_name": "v1.14.0",
            "html_url": "https://github.com/Rubyherp/island/releases/tag/v1.14.0",
            "body": "Faster gallery.\n\nFixes the HUD.",
            "draft": false,
            "prerelease": false,
            "assets": [
                ["name": "island-1.14.0.zip", "browser_download_url": "https://example.test/island-1.14.0.zip"],
                ["name": "notes.txt", "browser_download_url": "https://example.test/notes.txt"]
            ]
        ]
        guard let release = UpdateRules.release(from: payload, current: "1.13.4") else {
            fatalError("a normal release must be readable")
        }
        assert(release.version == "1.14.0", "The tag's v is stripped for comparison")
        assert(release.zipURL == "https://example.test/island-1.14.0.zip", "The zip asset is the download")
        assert(release.pageURL.hasSuffix("v1.14.0"))
        assert(release.notes.hasPrefix("Faster gallery"))
        assert(UpdateRules.offers(release, current: "1.13.4"))
        assert(!UpdateRules.offers(release, current: "1.14.0"), "The build you already have is not an update")
        print("PASS: a release payload yields version, notes, page and the zip asset")

        // Nothing that should not be offered is offered.
        assert(UpdateRules.release(from: ["tag_name": "v9.9.9", "draft": true], current: "1.0") == nil,
               "A draft does not exist for anyone else")
        assert(UpdateRules.release(from: ["tag_name": "v9.9.9", "prerelease": true], current: "1.0") == nil,
               "A beta is not pushed at a stable build")
        assert(UpdateRules.release(from: ["tag_name": "v9.9.9", "prerelease": true], current: "1.14.0-beta.1") != nil,
               "A beta build may be told about the next beta")
        assert(UpdateRules.release(from: ["body": "no tag"], current: "1.0") == nil,
               "A payload with no tag says nothing")
        print("PASS: drafts, unrequested betas and tagless payloads are refused")

        // A release whose zip is missing still tells the truth about its version.
        let noZip = UpdateRules.release(from: ["tag_name": "v1.15.0", "assets": []], current: "1.13.4")
        assert(noZip?.zipURL == nil && noZip?.version == "1.15.0")
        print("PASS: a release without an asset is still a version, just not a download")
    }
}
