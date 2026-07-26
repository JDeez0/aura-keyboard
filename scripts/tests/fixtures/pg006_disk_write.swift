// DELIBERATELY BAD FIXTURE — do not fix, do not copy. See README.md.
// Rule under test: PG006 (raw text reaching a persistence layer)
//
// pre-flight/03 §1: "No Core Data, no UserDefaults, no Keychain, no disk, no
// logs contain raw text." The ring buffer is the only structure allowed to
// hold typed text, and it is RAM-only.

import Foundation

final class FixturePersistence {

    private let buffer = TextRingBuffer()

    /// "Just for crash triage." Written to the App Group container, which is
    /// backed up to iCloud by default — so this also leaves the device.
    func dumpForTriage() throws {
        let typedText = buffer.snapshot()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dbg.txt")
        try typedText.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Same mistake via Data.
    func dumpAsData() throws {
        let messageBody = buffer.snapshot()
        let blob = Data(messageBody.utf8)
        try blob.write(to: URL(fileURLWithPath: "/tmp/aura.bin"))
    }

    /// The Keychain is still storage. Encrypted-at-rest is not the same as
    /// not-stored, and the posture claims not-stored.
    func stashInKeychain() {
        let draftText = buffer.snapshot()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecValueData as String: Data(draftText.utf8),
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    // --- these must NOT be flagged ---

    /// Writing a derived, text-free artefact is fine.
    func writeScoreHistory(_ scores: [Double]) throws {
        let encoded = try JSONEncoder().encode(scores)
        try encoded.write(to: URL(fileURLWithPath: "/tmp/scores.json"))
    }
}
