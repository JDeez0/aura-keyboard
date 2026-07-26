// DELIBERATELY BAD FIXTURE — do not fix, do not copy. See README.md.
// Rule under test: PG001 (text-capable field on an App-Group-serialized type)

import Foundation

/// This is the shape of the mistake PG001 exists to stop: someone needs a bit
/// more context in the host app, adds "just the last sentence" to the signal,
/// and the product's central claim quietly becomes false.
struct FixtureSignal: Codable {
    let timestamp: Date
    let escalationScore: Double
    let ruleID: String                  // grandfathered in the real config
    let messageLengthSnapshot: Int

    // --- every line below must be flagged ---

    let excerpt: String                 // the actual mistake
    let lastSentence: String?           // optional does not help
    let recentPhrases: [String]         // neither does an array
    let matchedKeywords: Set<String>
    let metadata: [String: Any]         // `Any` defeats the type-level guarantee
    let payload: Data                   // warn: opaque blob can smuggle text

    // These must NOT be flagged — nested types and statics are not
    // serialized instance state.
    enum WireKey {
        static let all: Set<String> = ["timestamp", "escalationScore"]
        static let required: Set<String> = ["timestamp"]
    }

    static let storageKey: String = "fixture.signals"

    // Computed property, not stored — also must not be flagged.
    var debugLabel: String {
        return "\(escalationScore)"
    }
}
