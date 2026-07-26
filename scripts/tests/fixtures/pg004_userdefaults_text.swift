// DELIBERATELY BAD FIXTURE — do not fix, do not copy. See README.md.
// Rule under test: PG004 (UserDefaults write that could contain raw text)

import Foundation

final class FixtureDefaults {

    static let appGroup = "group.com.jasper.aura"
    private let buffer = TextRingBuffer()

    /// "Just so the host app can show what triggered it." This is the single
    /// most likely way the posture gets broken in practice, because it is
    /// genuinely useful and looks harmless in a diff.
    func persistForHostApp() {
        let defaults = UserDefaults(suiteName: Self.appGroup)!
        let typedText = buffer.snapshot()
        defaults.set(typedText, forKey: "aura.lastMessage")
    }

    /// Tainted value, innocuous-looking key.
    func persistIndirect() {
        let defaults = UserDefaults(suiteName: Self.appGroup)!
        let snapshot = buffer.snapshot()
        defaults.set(snapshot, forKey: "aura.ctx")
    }

    /// Innocuous-looking value, key name gives it away.
    func persistByKeyName() {
        let defaults = UserDefaults(suiteName: Self.appGroup)!
        defaults.set(somethingOpaque(), forKey: "aura.draftText")
    }

    /// setValue is the same hazard by another name.
    func persistViaSetValue() {
        let defaults = UserDefaults(suiteName: Self.appGroup)!
        let messageBody = buffer.snapshot()
        defaults.setValue(messageBody, forKey: "aura.recent")
    }

    // --- these must NOT be flagged ---

    /// The legitimate path: encode the text-free signal struct.
    func emitSignal(_ signal: AuraSignal) {
        let defaults = UserDefaults(suiteName: Self.appGroup)!
        if let data = try? JSONEncoder().encode([signal]) {
            defaults.set(data, forKey: "aura.recentSignals")
        }
    }

    func persistSensitivity(_ level: Int) {
        let defaults = UserDefaults(suiteName: Self.appGroup)!
        defaults.set(level, forKey: "aura.sensitivity")
    }

    private func somethingOpaque() -> Int { return 0 }
}
