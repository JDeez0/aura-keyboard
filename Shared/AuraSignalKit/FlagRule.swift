//
//  FlagRule.swift
//  AuraKeyboard
//
//  The language a user's own answer gets compiled into.
//
//  WHY A LANGUAGE AND NOT A SETTING
//  --------------------------------
//  Founder, 2026-08-15:
//
//      "IT DEPENDS ON WHAT THE USER SAYS ... WE NEED TO MAKE A SYSTEM THAT CAN
//       CREATE MANY DIFFERENT FIELDS, CONJOINT AND/OR DISJOINTED RULES,
//       DIFFERENT PERSONALIZATION OF LEVELS OF INTENSITY"
//
//  Two people want opposite things from the same app:
//
//      "long angry messages I'll regret"  ->  unusually long FOR ME
//                                             AND hostility above my own bar
//      "no more drunk texts"              ->  after 11pm on Fri/Sat
//                                             AND typing unusually sloppy for me
//                                             (length irrelevant, hostility irrelevant)
//
//  The first is a conjunction over content and size. The second is a conjunction
//  over time and motor control, and would be actively wrong for the first user.
//  Neither is a "sensitivity" slider, and no fixed field list covers the third
//  person who has not asked yet. So the shape below is a small predicate
//  language: signals, thresholds that may be absolute or relative to the person,
//  and a boolean tree over them.
//
//  THE THREE DESIGN DECISIONS THAT MATTER
//  --------------------------------------
//  1. CRISP CONDITIONS OVER GRADED SIGNALS. Every signal reports a continuous
//     value, and every condition turns it into yes/no at a threshold stated in a
//     unit the user recognises. The tempting alternative — fuzzy min/max over
//     graded truth — combines more smoothly but is untunable and unexplainable:
//     nobody can say why 0.61 fired and 0.59 did not. The product's hard
//     requirement is that ordinary messages are never flagged, and predictable
//     beats smooth for that.
//
//  2. THREE-VALUED, NOT BOOLEAN. A condition whose signal has no reading yet —
//     a personal baseline still calibrating, a sensor absent — is UNKNOWN, not
//     false. This is the difference between a system that stays quiet while it
//     learns and one that fires wrongly the moment a user installs it. Kleene
//     semantics fall out correctly for free: `unknown AND yes` is unknown so the
//     rule holds its tongue, while `unknown OR yes` is yes because the other
//     branch already settled it. Treating unknown as false would silently turn
//     every AND-rule into "fire on whatever we can currently measure", which is
//     the worst possible failure for this product.
//
//  3. EVALUATION EXPLAINS ITSELF. Every evaluation returns which conditions
//     fired and why, because the nudge has to be able to say the user's own
//     reason back to them — `content-and-voice.md` makes that the thing which
//     licenses interrupting someone at all.
//

import Foundation

// MARK: - Signals

/// A measurable thing about a message or the moment it is being written.
///
/// Deliberately open to extension: adding a case is how the system grows to
/// cover a need nobody has voiced yet, and nothing here assumes which subset a
/// given person's rule uses.
public enum SignalKind: String, Codable, Hashable, Sendable, CaseIterable {
    /// Characters typed in the current message.
    case messageLength
    /// How hostile the content is, 0...1. The retargeted content model.
    case hostility
    /// Local hour, 0..<24.
    case hourOfDay
    /// 1 = Sunday … 7 = Saturday, matching `Calendar`.
    case dayOfWeek
    // No typing-speed case, and this is the one extension the enum is closed to.
    // Characters per second is keystroke timing, which is biometric data under
    // the EU AI Act (Prohibited Practices Guidelines ¶251) and Washington RCW
    // 19.373.010(4)(b) — adding it reclassifies Aura as an emotion-recognition
    // system. See planning/04-risk-register.md R30. `composeDuration` below
    // covers "sent in a hurry" without characterising HOW the person types.
    /// Backspaces per 100 characters — a motor-control proxy.
    case correctionRate
    /// Seconds spent composing so far.
    case composeDuration
}

/// Whether a threshold is stated in absolute units or relative to this person.
///
/// This is where "different personalization of levels of intensity" lives. The
/// SAME condition — "long message" — is `.absolute(500)` for someone who wants a
/// hard cap and `.personalDeviation(3.5)` for someone who wants "long for me",
/// and the difference is one field rather than two code paths.
public enum Scale: String, Codable, Hashable, Sendable {
    /// The signal's own units: characters, hours, characters per second.
    case absolute
    /// Modified z-score against this user's own history. See `PersonalBaseline`.
    case personal
}

public enum Comparison: String, Codable, Hashable, Sendable {
    case atLeast
    case atMost
}

// MARK: - Truth

/// Kleene three-valued logic. `unknown` is load-bearing — see the header.
public enum Truth: String, Codable, Sendable {
    case yes, no, unknown

    public static prefix func ! (t: Truth) -> Truth {
        switch t { case .yes: return .no; case .no: return .yes; case .unknown: return .unknown }
    }

    /// `no` wins over `unknown`: one settled failure decides a conjunction, so a
    /// rule with a still-calibrating branch is not stuck forever when another
    /// branch has already ruled it out.
    static func and(_ values: [Truth]) -> Truth {
        if values.contains(.no) { return .no }
        if values.contains(.unknown) { return .unknown }
        return .yes
    }

    /// Mirror image: one settled success decides a disjunction.
    static func or(_ values: [Truth]) -> Truth {
        if values.contains(.yes) { return .yes }
        if values.contains(.unknown) { return .unknown }
        return .no
    }
}

// MARK: - Evidence

/// What is known about the current moment.
///
/// A missing entry is not zero, it is unknown — which is why the accessors
/// return optionals and every caller has to say what it does about that.
public struct Evidence: Equatable, Sendable {
    public var absolute: [SignalKind: Double]
    public var personal: [SignalKind: Double]

    public init(absolute: [SignalKind: Double] = [:], personal: [SignalKind: Double] = [:]) {
        self.absolute = absolute
        self.personal = personal
    }

    public func value(_ signal: SignalKind, _ scale: Scale) -> Double? {
        scale == .absolute ? absolute[signal] : personal[signal]
    }

    /// Everything the keyboard knows about the message being typed, assembled in
    /// one place.
    ///
    /// THIS LIVES HERE, AND NOT IN THE KEYBOARD CONTROLLER, FOR ONE REASON. The
    /// controller is UIKit, so it is excluded from the Linux build and no test
    /// can reach it (`Package.swift`). Evidence assembly is the contract the
    /// whole rule language rests on — a signal missing here is a rule condition
    /// that silently evaluates to `.unknown` forever — and a contract nothing
    /// can test is a contract nothing is holding. That is not hypothetical:
    /// `hostility` was omitted from the controller's version, which made every
    /// `.all` rule mentioning harshness permanently unable to fire, and no test
    /// in the repo could see it.
    ///
    /// Every parameter is optional because unknown is a real answer here, and a
    /// deliberately different one from zero: a fresh install has no length
    /// baseline, and a message nobody has typed into yet has no compose
    /// duration. `nil` in means the signal is absent from the evidence, which
    /// the rule language reads as `.unknown` and stays quiet about.
    ///
    /// There is deliberately no typing-rate parameter. See `ComposeMetrics`.
    public static func forSample(
        hostility: Double?,
        hostilityDeviation: Double? = nil,
        messageLength: Int?,
        lengthDeviation: Double?,
        now: Date,
        calendar: Calendar = .current,
        correctionRate: Double?,
        composeDuration: TimeInterval?
    ) -> Evidence {
        var absolute: [SignalKind: Double] = [:]
        var personal: [SignalKind: Double] = [:]

        if let hostility { absolute[.hostility] = hostility }
        if let hostilityDeviation { personal[.hostility] = hostilityDeviation }
        if let messageLength { absolute[.messageLength] = Double(messageLength) }
        if let lengthDeviation { personal[.messageLength] = lengthDeviation }

        let parts = calendar.dateComponents([.hour, .minute, .weekday], from: now)
        if let hour = parts.hour {
            // Fractional, so "until 2am" includes 02:30 rather than snapping to
            // the hour and cutting half of it off.
            absolute[.hourOfDay] = Double(hour) + Double(parts.minute ?? 0) / 60.0
        }
        if let weekday = parts.weekday { absolute[.dayOfWeek] = Double(weekday) }

        if let correctionRate { absolute[.correctionRate] = correctionRate }
        if let composeDuration { absolute[.composeDuration] = composeDuration }

        return absolute.isEmpty && personal.isEmpty
            ? Evidence()
            : Evidence(absolute: absolute, personal: personal)
    }
}

// MARK: - Condition

public struct Condition: Codable, Equatable, Hashable, Sendable {
    public var signal: SignalKind
    public var scale: Scale
    public var comparison: Comparison
    public var threshold: Double

    public init(_ signal: SignalKind, _ scale: Scale = .absolute,
                _ comparison: Comparison = .atLeast, _ threshold: Double) {
        self.signal = signal
        self.scale = scale
        self.comparison = comparison
        self.threshold = threshold
    }

    public func evaluate(_ evidence: Evidence) -> Truth {
        guard let value = evidence.value(signal, scale) else { return .unknown }
        switch comparison {
        case .atLeast: return value >= threshold ? .yes : .no
        case .atMost:  return value <= threshold ? .yes : .no
        }
    }
}

// MARK: - The tree

/// A boolean tree over conditions. `all` is conjunction, `any` is disjunction,
/// `not` inverts — enough to express every rule shape asked for so far, and
/// nestable, so "long AND hostile, OR any time after 2am" is one value.
public indirect enum FlagRule: Equatable, Sendable {
    case when(Condition)
    case all([FlagRule])
    case any([FlagRule])
    case not(FlagRule)

    /// A rule that can never fire. The identity for `any`, and what an empty or
    /// unparseable rule collapses to — a rule nobody could write must be silent,
    /// never universally true.
    public static let never = FlagRule.any([])

    public func evaluate(_ evidence: Evidence) -> Truth {
        switch self {
        case .when(let condition):
            return condition.evaluate(evidence)
        case .all(let rules):
            // An empty conjunction is vacuously true in logic, which here would
            // mean "fire on everything". Refuse instead.
            guard !rules.isEmpty else { return .no }
            return Truth.and(rules.map { $0.evaluate(evidence) })
        case .any(let rules):
            guard !rules.isEmpty else { return .no }
            return Truth.or(rules.map { $0.evaluate(evidence) })
        case .not(let rule):
            return !rule.evaluate(evidence)
        }
    }

    /// Only `.yes` fires. `.unknown` explicitly does not — the system stays
    /// quiet while it is still learning about someone.
    public func fires(_ evidence: Evidence) -> Bool {
        evaluate(evidence) == .yes
    }

    /// Every condition in the tree, in order, with what it decided. This is what
    /// lets the nudge give the user their own reason back.
    public func trace(_ evidence: Evidence) -> [(condition: Condition, truth: Truth)] {
        switch self {
        case .when(let c):      return [(c, c.evaluate(evidence))]
        case .all(let rules), .any(let rules): return rules.flatMap { $0.trace(evidence) }
        case .not(let rule):    return rule.trace(evidence)
        }
    }

    /// The signals this rule needs. The keyboard uses it to avoid computing
    /// anything nobody asked for — a rule about time of day must not pay for
    /// hostility scoring.
    public var requiredSignals: Set<SignalKind> {
        switch self {
        case .when(let c):      return [c.signal]
        case .all(let rules), .any(let rules):
            return rules.reduce(into: Set<SignalKind>()) { $0.formUnion($1.requiredSignals) }
        case .not(let rule):    return rule.requiredSignals
        }
    }

    /// Guard against a malformed or maliciously deep rule crossing the App Group.
    public var depth: Int {
        switch self {
        case .when:             return 1
        case .not(let rule):    return 1 + rule.depth
        case .all(let rules), .any(let rules):
            return 1 + (rules.map(\.depth).max() ?? 0)
        }
    }

    public var conditionCount: Int {
        switch self {
        case .when:             return 1
        case .not(let rule):    return rule.conditionCount
        case .all(let rules), .any(let rules): return rules.reduce(0) { $0 + $1.conditionCount }
        }
    }
}

// MARK: - Codable

/// Hand-written because an indirect enum has no synthesised conformance, and
/// because the wire form has to survive a version of the app that does not know
/// a newer `SignalKind`: an unrecognised node decodes to `.never` rather than
/// throwing, so one unknown signal disables that rule instead of corrupting the
/// user's whole document.
extension FlagRule: Codable {
    private enum CodingKeys: String, CodingKey { case kind, condition, rules, rule }
    private enum Kind: String, Codable { case when, all, any, not, never }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        guard let kind = try? box.decode(Kind.self, forKey: .kind) else { self = .never; return }
        switch kind {
        case .when:
            guard let c = try? box.decode(Condition.self, forKey: .condition) else { self = .never; return }
            self = .when(c)
        case .all:
            self = .all((try? box.decode([FlagRule].self, forKey: .rules)) ?? [])
        case .any:
            self = .any((try? box.decode([FlagRule].self, forKey: .rules)) ?? [])
        case .not:
            guard let r = try? box.decode(FlagRule.self, forKey: .rule) else { self = .never; return }
            self = .not(r)
        case .never:
            self = .never
        }
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .when(let c):
            try box.encode(Kind.when, forKey: .kind); try box.encode(c, forKey: .condition)
        case .all(let rules):
            try box.encode(Kind.all, forKey: .kind); try box.encode(rules, forKey: .rules)
        case .any(let rules):
            try box.encode(Kind.any, forKey: .kind); try box.encode(rules, forKey: .rules)
        case .not(let rule):
            try box.encode(Kind.not, forKey: .kind); try box.encode(rule, forKey: .rule)
        }
    }
}

// MARK: - Validation

public enum FlagRuleValidation {
    /// Bounds on what may cross the App Group and run on the typing path.
    public static let maximumDepth = 6
    public static let maximumConditions = 24

    public enum Problem: Equatable, Sendable {
        case empty
        case tooDeep(Int)
        case tooManyConditions(Int)
        /// A rule that fires on evidence alone, with nothing to distinguish an
        /// ordinary message. The founder's requirement is that ordinary messages
        /// are never flagged; a rule with no condition on content, size or state
        /// cannot honour that.
        case firesOnEverything
    }

    public static func problems(with rule: FlagRule) -> [Problem] {
        var found: [Problem] = []
        if rule.conditionCount == 0 { found.append(.empty) }
        if rule.depth > maximumDepth { found.append(.tooDeep(rule.depth)) }
        if rule.conditionCount > maximumConditions {
            found.append(.tooManyConditions(rule.conditionCount))
        }
        // Evidence so extreme no real message produces it. If the rule still
        // fires on a blank, ordinary moment, it is not selective.
        let ordinary = Evidence(
            absolute: [.messageLength: 20, .hostility: 0.0, .hourOfDay: 14, .dayOfWeek: 3,
                       .correctionRate: 4, .composeDuration: 8],
            personal: [.messageLength: 0, .hostility: 0,
                       .correctionRate: 0, .composeDuration: 0])
        if rule.conditionCount > 0, rule.fires(ordinary) { found.append(.firesOnEverything) }
        return found
    }

    public static func isUsable(_ rule: FlagRule) -> Bool { problems(with: rule).isEmpty }
}
