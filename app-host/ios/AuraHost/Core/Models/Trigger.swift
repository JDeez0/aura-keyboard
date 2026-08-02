//
//  Trigger.swift
//  AuraHost — Core/Models
//
//  "The user defines what 'escalating' means for *them*" — planning/00-v1-scope.md §A-1.
//
//  A trigger is the user's answer to "when should Aura step in?", expressed in their own
//  words plus the numbers those words map to. Everything here is evaluated host-side
//  against derived `AuraSignal`s; nothing in this type ever sees typed text.
//

import Foundation
import AuraSignalKit

/// How eager the user wants Aura to be. Maps to a score threshold.
///
/// Higher sensitivity == lower threshold == more interventions. Defaults sit on the
/// cautious side because `planning/00-v1-scope.md` §A explicitly tunes for precision
/// over recall: a missed nudge costs nothing, a false lockout costs trust.
enum Sensitivity: String, Codable, Sendable, CaseIterable, Identifiable {
    case gentle
    case balanced
    case strict

    var id: String { rawValue }

    var threshold: Double {
        switch self {
        case .gentle:   return 0.85
        case .balanced: return 0.78  // Matches the model's calibrated threshold (classifier/README.md §Operating point)
        case .strict:   return 0.55
        }
    }

    var title: String {
        switch self {
        case .gentle:   return "Gentle"
        case .balanced: return "Balanced"
        case .strict:   return "Watchful"
        }
    }

    var subtitle: String {
        switch self {
        case .gentle:   return "Only when it's clearly heated. Fewest interruptions."
        case .balanced: return "Steps in when things are escalating. A good starting point."
        case .strict:   return "Speaks up early. Expect it to be wrong sometimes."
        }
    }
}

/// How many elevated samples, within what window, before the trigger counts as real.
///
/// The keyboard samples roughly every 3 seconds, so `count: 2, window: 30` means
/// "still elevated a few seconds later" — which filters the single-sample spikes that
/// dominate the classifier's false positives.
struct SustainCondition: Codable, Sendable, Hashable {
    var requiredSamples: Int
    var window: TimeInterval

    init(requiredSamples: Int, window: TimeInterval) {
        self.requiredSamples = max(1, requiredSamples)
        self.window = max(1, window)
    }

    static let immediate = SustainCondition(requiredSamples: 1, window: 15)
    static let `default` = SustainCondition(requiredSamples: 2, window: 30)
    static let patient = SustainCondition(requiredSamples: 4, window: 60)

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            requiredSamples: try c.decode(Int.self, forKey: .requiredSamples),
            window: try c.decode(TimeInterval.self, forKey: .window)
        )
    }
}

/// A wrapping window of the day, in minutes past local midnight. `22:00–02:00` is
/// expressed as `start: 1320, end: 120` and handled correctly.
struct TimeWindow: Codable, Sendable, Hashable {
    var startMinute: Int
    var endMinute: Int

    init(startMinute: Int, endMinute: Int) {
        self.startMinute = ((startMinute % 1440) + 1440) % 1440
        self.endMinute = ((endMinute % 1440) + 1440) % 1440
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            startMinute: try c.decode(Int.self, forKey: .startMinute),
            endMinute: try c.decode(Int.self, forKey: .endMinute)
        )
    }

    /// Empty window (start == end) means "always", not "never" — the friendlier failure.
    func contains(_ date: Date, calendar: Calendar) -> Bool {
        guard startMinute != endMinute else { return true }
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        if startMinute < endMinute {
            return minute >= startMinute && minute < endMinute
        } else {
            return minute >= startMinute || minute < endMinute   // wraps midnight
        }
    }

    static let lateNight = TimeWindow(startMinute: 22 * 60, endMinute: 4 * 60)
}

struct Trigger: Codable, Sendable, Hashable, Identifiable {

    var id: TriggerID

    /// The user's own description of the moment they want caught — "when I'm arguing
    /// with my brother", "long angry replies at night". This is a **label**, shown back
    /// to them and given to the reflection engine so the bot can explain itself in their
    /// language. It is not matched against typed text; the host never sees typed text.
    var userDescription: UserAuthoredText

    /// Words the user says signal trouble for them. Pushed host→keyboard in
    /// `KeyboardConfig` for on-device matching.
    ///
    /// NOT YET CONSUMED: the keyboard extension
    /// (`app-host/keyboards/ios/AuraKeyboardController.swift`) currently emits a single
    /// classifier score and ignores cues. Storing them here is the forward half of the
    /// contract; the keyboard half is filed as an issue rather than faked. The rule
    /// editor labels this field accordingly.
    var keywordCues: [UserAuthoredText]

    var sensitivity: Sensitivity

    /// Advanced escape hatch. When set, wins over `sensitivity`.
    var thresholdOverride: Double?

    /// Ignore short bursts. A two-word reply is rarely the thing someone regrets.
    var minimumMessageLength: Int

    var sustain: SustainCondition

    /// Minimum gap between firings of this rule. Stops one bad conversation from
    /// producing six lockouts.
    var cooldown: TimeInterval

    /// Optional "only during these hours".
    var activeHours: TimeWindow?

    init(
        id: TriggerID = TriggerID(),
        userDescription: UserAuthoredText,
        keywordCues: [UserAuthoredText] = [],
        sensitivity: Sensitivity = .balanced,
        thresholdOverride: Double? = nil,
        minimumMessageLength: Int = 60,
        sustain: SustainCondition = .default,
        cooldown: TimeInterval = 15 * 60,
        activeHours: TimeWindow? = nil
    ) {
        self.id = id
        self.userDescription = userDescription
        self.keywordCues = keywordCues
        self.sensitivity = sensitivity
        self.thresholdOverride = thresholdOverride.map { min(max($0, 0.0), 1.0) }
        self.minimumMessageLength = max(0, minimumMessageLength)
        self.sustain = sustain
        self.cooldown = max(0, cooldown)
        self.activeHours = activeHours
    }

    /// The number the evaluator actually compares against. Clamped here as well as in
    /// `init`, so a decoded-from-disk trigger cannot carry an out-of-range threshold.
    var effectiveThreshold: Double {
        let raw = thresholdOverride ?? sensitivity.threshold
        guard raw.isFinite else { return sensitivity.threshold }
        return min(max(raw, 0.0), 1.0)
    }
}
