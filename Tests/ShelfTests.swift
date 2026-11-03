import Foundation

/// What the shelf keeps, what it refuses, and what it warns about — asserted
/// against real files in a temporary folder.
@main
struct ShelfTests {
    static func main() {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("island-shelf-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        adding(root)
        identityAcrossLinks(root)
        missingFiles(root)
        persistence(root)
        print("PASS: shelf — duplicates, links, non-file drops, missing files and stored paths")
    }

    static func make(_ name: String, in root: URL) -> URL {
        let url = root.appendingPathComponent(name)
        FileManager.default.createFile(atPath: url.path, contents: Data("x".utf8))
        return url
    }

    static func adding(_ root: URL) {
        let a = make("a.txt", in: root)
        let b = make("b.txt", in: root)

        var shelf = ShelfRules.adding([a], to: [])
        assert(shelf == [a], "A dropped file joins the shelf")
        shelf = ShelfRules.adding([a], to: shelf)
        assert(shelf == [a], "Dropping the same file twice does not add a second row")
        shelf = ShelfRules.adding([b], to: shelf)
        assert(shelf == [a, b], "New files append in the order they arrive")

        let messy = URL(fileURLWithPath: root.path + "/./sub/../a.txt")
        assert(ShelfRules.adding([messy], to: [a]).count == 1,
               "A path that resolves to the same file is the same file")

        let twice = ShelfRules.adding([b, b], to: [a])
        assert(twice == [a, b], "Duplicates inside one drop collapse too")

        let web = URL(string: "https://example.com/report.pdf")!
        let mail = URL(string: "mailto:someone@example.com")!
        assert(ShelfRules.adding([web, mail], to: [a]) == [a],
               "A web or mail link is not a file and is not shelved")
        print("PASS: drops dedupe by file, keep order, and reject non-file URLs")
    }

    /// A hardlink is a second name for the same bytes. The shelf used to list
    /// both and then delete only one row, leaving a file that still existed.
    static func identityAcrossLinks(_ root: URL) {
        let original = make("original.txt", in: root)
        let link = root.appendingPathComponent("link.txt")
        try? FileManager.default.linkItem(at: original, to: link)
        guard FileManager.default.fileExists(atPath: link.path) else {
            return assert(false, "Could not create the hard link the test needs")
        }

        assert(ShelfRules.identity(of: original) == ShelfRules.identity(of: link),
               "Two names for one file share an identity")
        assert(ShelfRules.adding([link], to: [original]) == [original],
               "Shelving the second name of a file already on the shelf adds nothing")

        let other = make("different.txt", in: root)
        assert(ShelfRules.identity(of: other) != ShelfRules.identity(of: original),
               "Different files keep different identities")
        assert(ShelfRules.adding([other], to: [original]).count == 2)
        print("PASS: a hard link to a shelved file is recognised as the same file")
    }

    static func missingFiles(_ root: URL) {
        let here = make("here.txt", in: root)
        let gone = root.appendingPathComponent("gone.txt")
        let alsoGone = root.appendingPathComponent("also-gone.txt")

        let result = ShelfRules.available([here, gone, alsoGone]) {
            FileManager.default.fileExists(atPath: $0.path)
        }
        assert(result.available == [here], "Only files still on disk are offered to Preview, AirDrop or Remove")
        assert(result.missing == 2, "The count drives the one warning, rather than one per file")

        let none = ShelfRules.available([gone]) { _ in false }
        assert(none.available.isEmpty && none.missing == 1)
        let all = ShelfRules.available([here]) { _ in true }
        assert(all.available == [here] && all.missing == 0)
        assert(ShelfRules.available([], exists: { _ in true }).available.isEmpty)
        print("PASS: a selection is split into available files and a count of the missing")
    }

    static func persistence(_ root: URL) {
        let spaced = make("CS2100 Notes (Hou Jin).pdf", in: root)
        let unicode = make("菜单.pdf", in: root)
        let paths = ShelfRules.paths(for: [spaced, unicode])
        assert(paths == [spaced.path, unicode.path], "The shelf stores paths, not URLs")
        assert(ShelfRules.urls(from: paths) == [spaced, unicode],
               "Spaces, brackets and non-Latin names survive the round trip")
        assert(ShelfRules.urls(from: []).isEmpty)
        print("PASS: stored paths round-trip, including spaces and non-Latin names")
    }
}
