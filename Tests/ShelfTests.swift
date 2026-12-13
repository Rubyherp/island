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
        newestFirstOrder(root)
        identityAcrossLinks(root)
        missingFiles(root)
        persistence(root)
        print("PASS: shelf — newest-first order, duplicates, links, non-file drops, missing files and stored paths")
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
        assert(shelf == [b, a], "The newest file is at the top, not the bottom of the shelf")
        assert(ShelfRules.adding([a], to: [b, a]) == [b, a],
               "A file already on the shelf keeps its place instead of jumping back to the top")

        // One drop is one moment: its files keep the order Finder handed them over in, at the top.
        let c = make("c.txt", in: root)
        let d = make("d.txt", in: root)
        assert(ShelfRules.adding([c, d], to: [b, a]) == [c, d, b, a],
               "A batch goes on top as a block, in the order it arrived")

        let messy = URL(fileURLWithPath: root.path + "/./sub/../a.txt")
        assert(ShelfRules.adding([messy], to: [a]).count == 1,
               "A path that resolves to the same file is the same file")

        let twice = ShelfRules.adding([b, b], to: [a])
        assert(twice == [b, a], "Duplicates inside one drop collapse too")

        let web = URL(string: "https://example.com/report.pdf")!
        let mail = URL(string: "mailto:someone@example.com")!
        assert(ShelfRules.adding([web, mail], to: [a]) == [a],
               "A web or mail link is not a file and is not shelved")
        print("PASS: drops dedupe by file, land on top newest-first, and reject non-file URLs")
    }

    /// The shelf reads newest first; a shelf saved by a build that read oldest first has to be
    /// turned over exactly once, or every start would flip the list again.
    static func newestFirstOrder(_ root: URL) {
        let legacy = ["/tmp/oldest.pdf", "/tmp/middle.pdf", "/tmp/newest.png"]
        assert(ShelfRules.adoptingNewestFirst(legacy) == Array(legacy.reversed()),
               "A stored oldest-first shelf is turned over once when it is read")
        assert(ShelfRules.adoptingNewestFirst([]).isEmpty)
        assert(ShelfRules.adoptingNewestFirst(["only"]) == ["only"])

        let oldest = make("page-1.png", in: root)
        let middle = make("page-2.png", in: root)
        let newest = make("page-3.png", in: root)
        // The shelf shows them newest first; the PDF still reads oldest page first, so a merged
        // document does not come out backwards.
        let shelf = ShelfRules.adding([oldest, middle, newest], to: [])
        assert(shelf == [oldest, middle, newest])
        assert(ShelfRules.pageOrder(shelf) == [newest, middle, oldest],
               "A merged PDF keeps the order the files were added in: oldest page first")
        assert(ShelfRules.pageOrder([]).isEmpty)
        assert(ShelfRules.pageOrder([newest]) == [newest])
        print("PASS: the shelf reads newest first, a legacy shelf is adopted once, PDF pages run oldest first")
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
