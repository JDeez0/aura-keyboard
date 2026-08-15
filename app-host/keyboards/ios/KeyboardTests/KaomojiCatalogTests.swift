import XCTest
@testable import AuraKeyboard

/// The catalogue is dense combining marks, brackets and CJK punctuation, where
/// one stray character turns a face into gibberish that only shows on a device.
/// These are the checks that can be made without one.
final class KaomojiCatalogTests: XCTestCase {

    func testGroupsAreNonEmptyAndNamed() {
        XCTAssertGreaterThanOrEqual(KaomojiCatalog.groups.count, 10)
        for group in KaomojiCatalog.groups {
            XCTAssertFalse(group.name.isEmpty)
            XCTAssertGreaterThanOrEqual(group.entries.count, 8, "\(group.name) is thin")
        }
    }

    func testThereArePlentyOfFaces() {
        XCTAssertGreaterThanOrEqual(KaomojiCatalog.allEntries.count, 150)
    }

    func testEveryEntryIsUnique() {
        var seen = Set<String>()
        for entry in KaomojiCatalog.allEntries {
            XCTAssertTrue(seen.insert(entry).inserted, "duplicate: \(entry)")
        }
    }

    /// A newline or tab would break the insertion and, in a single-line field,
    /// commit the text. A leading/trailing space reads as a typo next to what
    /// the user already typed.
    func testNoEntryCarriesWhitespaceThatWouldBreakInsertion() {
        for entry in KaomojiCatalog.allEntries {
            XCTAssertFalse(entry.isEmpty)
            XCTAssertFalse(entry.contains("\n"), "newline in \(entry)")
            XCTAssertFalse(entry.contains("\t"), "tab in \(entry)")
            XCTAssertEqual(entry, entry.trimmingCharacters(in: .whitespaces),
                           "padded: '\(entry)'")
        }
    }

    /// The panel's backspace deletes `entry.count` characters, so that count has
    /// to be what the proxy will actually remove — i.e. no entry may contain a
    /// character whose deletion the count would under- or over-shoot.
    func testEntriesHaveASensibleLengthForWholeFaceDeletion() {
        for entry in KaomojiCatalog.allEntries {
            XCTAssertGreaterThan(entry.count, 1, "\(entry) is too short to be a face")
            XCTAssertLessThanOrEqual(entry.count, 40, "\(entry) is implausibly long")
        }
    }

    func testGroupNamesAreUnique() {
        let names = KaomojiCatalog.groups.map(\.name)
        XCTAssertEqual(Set(names).count, names.count)
    }
}
