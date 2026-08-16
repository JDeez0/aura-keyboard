//
//  KeyboardConfig.swift
//  AuraKeyboard
//
//  The keyboard's half of the host→keyboard config contract, plus the two pieces of
//  decision logic that depend on it: keyword-cue matching and the nudge threshold.
//
//  The wire *shape* (`KeyboardConfig`, `KeyboardHeartbeat`, `AuraWire`) lives in
//  `Shared/AuraSignalKit/` because it is shared with the host app and must have exactly
//  one declaration. What lives HERE is everything that touches the ring buffer — cue
//  matching in particular. That placement is deliberate: `app-host/keyboards/**` is the
//  tree `scripts/privacy_guard.py` treats as the keyboard target (PG003/PG007/PG008), and
//  code that reads typed text belongs where those rules apply to it.
//
//  ------------------------------------------------------------------------------
//  WHAT THE HOST WRITES, AND HOW
//  ------------------------------------------------------------------------------
//  `KeyboardBridge.writeConfig(_:)` encodes a `KeyboardConfig` with
//  `AuraCoders.documentEncoder` (ISO-8601 dates, sorted keys, pretty-printed) and writes
//  it to `StoreFile.keyboardConfig` — the file `aura-keyboard-config.json` in the shared
//  App Group container, at data-protection class
//  `.completeFileProtectionUntilFirstUserAuthentication`.
//
//  So this reader must use an ISO-8601 date strategy, not the wire decoder's default.
//  (`KeyboardConfig` happens to have no `Date` field today, so the strategies agree by
//  accident. Matching the host's encoder anyway is the difference between "correct" and
//  "correct until someone adds a timestamp".)
//
//  Reading requires Full Access — the shared container is closed without it — which is
//  the same gate content analysis already sits behind, so the config is never needed on
//  a path that cannot reach it.
//
//  ------------------------------------------------------------------------------
//  WHY THE DEFAULT IS "ANALYSE", NOT "DON'T"
//  ------------------------------------------------------------------------------
//  The file is absent on a fresh install until the host app first pushes rules. Failing
//  closed there would mean a keyboard that silently does nothing for a user who has
//  granted Full Access and completed onboarding, with no error anywhere. The default
//  therefore reproduces the behaviour this build had before config existed: analyse,
//  using the classifier's own declared operating point. `isFromHost` records which of
//  the two situations we are in, so the threshold logic can tell "the user chose 0.85"
//  apart from "nobody has told us anything".
//

import Foundation
import AuraClassifierKit
import AuraSignalKit

// MARK: - What was loaded

/// A config plus the provenance of the numbers in it.
public struct LoadedKeyboardConfig: Equatable, Sendable {

    public let config: KeyboardConfig
    /// True when this came from a file the host app actually wrote.
    public let isFromHost: Bool

    public init(config: KeyboardConfig, isFromHost: Bool) {
        self.config = config
        self.isFromHost = isFromHost
    }

    /// The safe default: the behaviour this keyboard had before it read config at all.
    ///
    /// `lowestThreshold` is 0 and deliberately unused in this state — `isFromHost` is
    /// false, so `NudgePolicy` falls back to the classifier's own threshold rather than
    /// treating 0 as "nudge on everything".
    public static let fallback = LoadedKeyboardConfig(
        config: KeyboardConfig(
            isContentAnalysisEnabled: true,
            lowestThreshold: 0,
            minimumMessageLength: NudgePolicy.minimumScoreableLength,
            sampleInterval: 3.0,
            nudgePrompt: KeyboardConfig.defaultPrompt,
            keywordCues: []
        ),
        isFromHost: false
    )
}

// MARK: - Reading it

/// Reads the config the host app pushed into the shared container.
///
/// Read-only by construction: there is no write path in this type. The keyboard's only
/// outbound channels are `SignalEmitter` (signals) and `SignalEmitter.writeHeartbeat`.
public enum KeyboardConfigStore {

    /// - Parameter capabilities: without Full Access the shared container is unreachable,
    ///   so the bundled default is returned without touching the filesystem.
    public static func load(
        capabilities: KeyboardCapabilities,
        containerIdentifier: String = AuraWire.sharedContainerIdentifier
    ) -> LoadedKeyboardConfig {
        guard capabilities.canWriteSharedContainer else { return .fallback }
        guard let url = containerFileURL(containerIdentifier) else { return .fallback }
        guard let bytes = try? Data(contentsOf: url), !bytes.isEmpty else { return .fallback }
        return decode(bytes)
    }

    /// Split out so it is unit-testable with no App Group, no device and no filesystem.
    public static func decode(_ bytes: Data) -> LoadedKeyboardConfig {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601        // matches AuraCoders.documentEncoder
        guard let decoded = try? decoder.decode(KeyboardConfig.self, from: bytes) else {
            return .fallback
        }
        // Fail closed on a version this build does not implement: an unknown config is
        // more dangerous than no config, because its numbers would be applied as if
        // they meant what they mean today.
        guard decoded.version == KeyboardConfig.currentVersion else { return .fallback }
        return LoadedKeyboardConfig(config: decoded.sanitized(), isFromHost: true)
    }

    private static func containerFileURL(_ identifier: String) -> URL? {
        #if canImport(Darwin)
        guard let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: identifier
        ) else { return nil }
        return base.appendingPathComponent(AuraWire.configFilename, isDirectory: false)
        #else
        // App Groups are an Apple-platform concept and swift-corelibs-foundation has no
        // `containerURL(forSecurityApplicationGroupIdentifier:)`. This file is compiled
        // on Linux only to unit-test the pure logic below, where `load` never gets past
        // the capability guard anyway. Everything interesting is in `decode`, which
        // takes bytes and does no I/O.
        _ = identifier
        return nil
        #endif
    }
}

// MARK: - Keyword cues

/// The user's own words, matched on device against the ring buffer.
///
/// This has to happen here. The host never sees typed text, so it cannot match cues
/// itself — `planning/00-v1-scope.md` §A-1 ("the user defines what escalating means for
/// *them*") is unimplementable anywhere but inside this process.
///
/// PRIVACY: a match produces a `Bool` and nothing else. Which cue matched, where it
/// matched, and how many matched are all discarded before this type returns. `AuraSignal`
/// has no field that could carry any of it, and nothing here logs.
public struct KeywordCueSet: Equatable, Sendable {

    /// Cues shorter than this match far too much ("no", "ok") and would turn the
    /// threshold shift into a permanent discount.
    public static let minimumCueLength = 3

    /// Cap on how many cues are matched per sample. Matching is O(cues × buffer) and this
    /// runs on the main thread of a memory-capped extension every `sampleInterval`
    /// seconds; an unbounded list from a decoded file must not be able to stall typing.
    public static let maximumCues = 64

    private let cues: [String]

    public init(_ authored: [UserAuthoredText]) {
        var seen = Set<String>()
        var kept: [String] = []
        for entry in authored {
            let folded = KeywordCueSet.fold(entry.value)
            guard folded.count >= KeywordCueSet.minimumCueLength else { continue }
            guard seen.insert(folded).inserted else { continue }
            kept.append(folded)
            if kept.count == KeywordCueSet.maximumCues { break }
        }
        cues = kept
    }

    public var isEmpty: Bool { cues.isEmpty }
    public var count: Int { cues.count }

    /// True when any cue occurs in `candidate` on word boundaries.
    ///
    /// Boundary-checked so "ass" does not fire on "class" and "hate" does not fire on
    /// "whatever". The check is applied per side, and only on a side where the cue itself
    /// ends in a word character — so a punctuation cue like "!!!" still matches mid-word.
    public func matches(_ candidate: String) -> Bool {
        guard !cues.isEmpty else { return false }
        let hay = KeywordCueSet.fold(candidate)
        guard !hay.isEmpty else { return false }
        for cue in cues where KeywordCueSet.occurs(cue, in: hay) { return true }
        return false
    }

    // MARK: Normalisation

    /// Lowercase, strip diacritics, collapse whitespace runs to a single space, trim.
    ///
    /// Applied to both sides so "Shut   Up" in the buffer matches the cue "shut up".
    /// This is a comparison key held for the duration of one call and then dropped — it
    /// is not a digest, it is not stored, and it never leaves this type.
    static func fold(_ raw: String) -> String {
        let lowered = raw.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                  locale: nil)
        var out = ""
        out.reserveCapacity(lowered.count)
        var pendingSpace = false
        for character in lowered {
            if character.isWhitespace || character.isNewline {
                if !out.isEmpty { pendingSpace = true }
                continue
            }
            if pendingSpace {
                out.append(" ")
                pendingSpace = false
            }
            out.append(character)
        }
        return out
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    private static func occurs(_ cue: String, in hay: String) -> Bool {
        guard !cue.isEmpty, hay.count >= cue.count else { return false }
        let guardStart = cue.first.map(isWordCharacter) ?? false
        let guardEnd = cue.last.map(isWordCharacter) ?? false

        var searchFrom = hay.startIndex
        while searchFrom < hay.endIndex,
              let found = hay.range(of: cue, range: searchFrom..<hay.endIndex) {
            let startOK = !guardStart
                || found.lowerBound == hay.startIndex
                || !isWordCharacter(hay[hay.index(before: found.lowerBound)])
            let endOK = !guardEnd
                || found.upperBound == hay.endIndex
                || !isWordCharacter(hay[found.upperBound])
            if startOK && endOK { return true }
            searchFrom = hay.index(after: found.lowerBound)
        }
        return false
    }
}

// MARK: - When to show the card

/// The nudge decision, as a pure value type so every branch is testable off-device.
///
/// ------------------------------------------------------------------------------
/// WHY MODULATORS SHIFT THE THRESHOLD RATHER THAN THE SCORE
/// ------------------------------------------------------------------------------
/// `AuraClassifier.score` is a Platt-calibrated probability: `nb.py` fits `a` and `b`
/// out-of-fold so that a score of 0.8 means something specific about how often that
/// sample is really escalating. Adding a constant to it — which is what this controller
/// used to do with its `lengthBonus` — destroys that property. 0.78 + 0.05 is not "0.83
/// probability of escalation"; it is a number with no interpretation, and it is the
/// number that gets emitted to the host and compared against the *user's* thresholds.
///
/// `planning/06-classifier-design.md` §6.3 describes the intended behaviour precisely:
/// "modulate by length context (longer message → slightly lower **threshold**)". So the
/// score stays untouched and the comparison point moves. Same nudges, intact calibration,
/// and the host keeps receiving a number that means what the model says it means.
public struct NudgePolicy: Equatable, Sendable {

    /// Floor for the operating point. Clamps a mis-calibrated model — or an over-eager
    /// user threshold — up, so the keyboard cannot become a nag.
    public static let thresholdFloor = 0.60

    /// Below this many characters the score is noise regardless of what the host asks for.
    ///
    /// A statement about the MODEL, not a rule about the user — which is the
    /// distinction that matters here, because a per-rule 60-character minimum
    /// that nobody set and no screen showed was silently stopping short
    /// messages from ever being judged, and was removed for exactly that reason.
    /// This one applies to everybody and is nobody's setting.
    ///
    /// Raised 20 -> 40 on 2026-08-16 at the founder's direction, after
    /// measuring what the earlier removal actually cost. The honest finding is
    /// that length is NOT the lever: on the labelled corpus the share of
    /// ordinary messages reaching a nudge is 12.8% at a floor of 20, 12.6% at
    /// 40 and 11.4% at 60, and it sits between 11% and 20% in every length band
    /// including 80+ characters. So this buys a fraction of a point, and the
    /// real driver of false alarms is the classifier's own precision at all
    /// lengths (its own cross-validated neutral false-nudge rate is 9.8%).
    ///
    /// Kept at 40 anyway because it is free, it is the conservative direction,
    /// and below roughly 30 characters the model is not merely imprecise but
    /// incoherent — it scores "ok" at 0.983 and "go die" at 0.001.
    public static let minimumScoreableLength = 40

    /// §A-1: length is a *secondary* contextual input, never the detection basis.
    public static let longMessageCharacters = 200
    public static let longMessageDelta = 0.05

    /// A cue the user wrote themselves is stronger evidence than raw length, and weaker
    /// than the classifier's own judgement. It is a modulator for the same reason length
    /// is: a single word should not be able to fire an intervention on its own
    /// (§A ship gate — precision over recall).
    public static let keywordCueDelta = 0.10

    /// The detector's own declared operating point (`EscalationDetecting.nudgeThreshold`).
    public let classifierThreshold: Double
    /// The lowest threshold across the user's enabled rules, or `nil` when the host has
    /// never pushed a config.
    public let hostThreshold: Double?
    /// False for `StubClassifier`, whose score already folds in its own length term —
    /// applying the length shift on top of that double-counts message length.
    public let appliesLengthModulation: Bool

    public init(classifierThreshold: Double,
                hostThreshold: Double?,
                appliesLengthModulation: Bool) {
        self.classifierThreshold = classifierThreshold
        self.hostThreshold = hostThreshold
        self.appliesLengthModulation = appliesLengthModulation
    }

    /// The user's threshold when they have expressed one, otherwise the model's.
    public var baseThreshold: Double {
        let raw = hostThreshold ?? classifierThreshold
        let usable = raw.isFinite ? raw : classifierThreshold
        return min(1.0, max(NudgePolicy.thresholdFloor, usable))
    }

    public func thresholdDelta(messageLength: Int, matchedKeywordCue: Bool) -> Double {
        var delta = 0.0
        if appliesLengthModulation, messageLength > NudgePolicy.longMessageCharacters {
            delta += NudgePolicy.longMessageDelta
        }
        if matchedKeywordCue {
            delta += NudgePolicy.keywordCueDelta
        }
        return delta
    }

    /// The comparison point for this sample.
    public func effectiveThreshold(messageLength: Int, matchedKeywordCue: Bool) -> Double {
        max(0.0, baseThreshold - thresholdDelta(messageLength: messageLength,
                                                matchedKeywordCue: matchedKeywordCue))
    }

    /// `personalFloor` is what this person's OWN ordinary writing scores at their
    /// chosen interruption rate (`ScoreBaseline`). It can only ever RAISE the
    /// bar, never lower it: a calm writer keeps the shipped behaviour, and only
    /// someone whose everyday writing would otherwise interrupt them is moved.
    /// Nil while there is too little of their writing to say anything.
    public func isElevated(score: Double, messageLength: Int, matchedKeywordCue: Bool,
                           personalFloor: Double? = nil) -> Bool {
        guard score.isFinite else { return false }
        let bar = effectiveThreshold(messageLength: messageLength,
                                     matchedKeywordCue: matchedKeywordCue)
        return score >= max(bar, personalFloor ?? 0)
    }
}
