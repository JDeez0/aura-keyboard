//
//  RuleConfig.swift
//  AuraKeyboard
//
//  What the onboarding conversation actually produces: a set of settings the
//  user can see, understand and change later.
//
//  WHY THERE IS A LAYER HERE AT ALL
//  --------------------------------
//  Founder, 2026-08-15: "all of these permutations within the onboarding should
//  inform a set of detailed user configs that can be edited with toggles and
//  sliders in the configs menu later."
//
//  Without this, the interview compiles straight to a `FlagRule` — a boolean
//  tree — and the settings screen has nothing to show but a sentence. The user
//  answered six questions and got an opaque object back, and the only way to
//  change their mind is to redo the whole conversation.
//
//  So the pipeline is three stages, each with one job:
//
//      Interview.State  ->  RuleConfig  ->  FlagRule
//      (what they said)     (what they      (what runs on
//                            can edit)       the typing path)
//
//  `RuleConfig` is the editable middle: one `Watch` per thing being watched,
//  each with an on/off toggle, a scale, and a threshold with real slider bounds
//  and a plain-language label. Turning a watch off is a toggle, not a
//  re-interview. Nudging a threshold is a slider that says what it means in
//  characters or in hours, never in standard deviations.
//
//  EVERYTHING IS ACCEPTABLE UNTIL CALLED OUT
//  -----------------------------------------
//  Founder: "derive the acceptable side by just assuming that literally
//  everything is acceptable except things that have been called out in the
//  onboarding/settings."
//
//  That is a default-accept posture and it is stronger than the alternative it
//  replaces. The interview no longer asks anyone to paste an ordinary message —
//  a strange request that made people justify their own normal writing. Instead
//  the user's whole distribution IS the acceptable set, so a threshold has to
//  clear their ordinary typing to be allowed at all, and the only thing they
//  ever have to supply is the small number of messages they wish they hadn't
//  sent. See `PersonalCalibration.threshold(regretted:ordinary:budget:)`.
//

import Foundation

/// One thing being watched, as it appears in Settings.
public struct Watch: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var signal: SignalKind
    public var isEnabled: Bool
    public var scale: Scale
    public var comparison: Comparison
    public var threshold: Double

    public var id: String { signal.rawValue }

    public init(signal: SignalKind, isEnabled: Bool = true, scale: Scale = .absolute,
                comparison: Comparison = .atLeast, threshold: Double) {
        self.signal = signal
        self.isEnabled = isEnabled
        self.comparison = comparison
        (self.scale, self.threshold) = Watch.answerable(signal: signal, scale: scale,
                                                        threshold: threshold)
    }

    /// Stored rules are repaired on the way in, not just new ones.
    ///
    /// Every rule already saved on a phone was written with the old default and
    /// holds an unanswerable harshness condition. Fixing only the code that
    /// builds new watches would leave those users exactly as broken as before,
    /// with nothing to tell them why, so the decoder normalises too.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let signal = try c.decode(SignalKind.self, forKey: .signal)
        self.signal = signal
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.comparison = try c.decodeIfPresent(Comparison.self, forKey: .comparison) ?? .atLeast
        (self.scale, self.threshold) = Watch.answerable(
            signal: signal,
            scale: try c.decodeIfPresent(Scale.self, forKey: .scale) ?? .absolute,
            threshold: try c.decode(Double.self, forKey: .threshold))
    }

    /// Force a watch onto a scale the keyboard can actually answer.
    ///
    /// The threshold cannot come along. A personal threshold is measured in
    /// standard deviations and an absolute one in the signal's own units, so
    /// carrying 3.5 across would read as "harsher than 3.5" on a scale that
    /// stops at 1.0 — silence again, by a different route. The default for the
    /// corrected scale is the honest replacement, and for harshness the pasted
    /// examples reset it the moment the interview is run again.
    static func answerable(signal: SignalKind, scale: Scale,
                           threshold: Double) -> (Scale, Double) {
        guard scale == .personal, !signal.hasPersonalBaseline else { return (scale, threshold) }
        return (.absolute, Interview.defaultThreshold(for: signal, scale: .absolute))
    }

    public var condition: Condition {
        Condition(signal, scale, comparison, threshold)
    }

    /// Slider bounds for this watch, in the units the threshold is stored in.
    ///
    /// Bounds are per signal AND per scale, because the same watch means very
    /// different numbers depending on which the user picked: "longer than 500
    /// characters" and "3.5 deviations longer than usual" cannot share a slider.
    public var range: (lower: Double, upper: Double, step: Double) {
        switch (signal, scale) {
        case (_, .personal):                return (1.5, 8.0, 0.1)
        case (.hostility, .absolute):       return (0.50, 1.0, 0.01)
        case (.messageLength, .absolute):   return (100, 3000, 25)
        case (.correctionRate, .absolute):  return (1, 40, 1)
        case (.composeDuration, .absolute): return (30, 1800, 30)
        case (.hourOfDay, .absolute):       return (0, 23, 1)
        case (.dayOfWeek, .absolute):       return (1, 7, 1)
        }
    }

    /// What this setting means, in words, at its current value.
    ///
    /// `baseline` lets a personal threshold be shown as a real number — "about
    /// 340 characters, for you" — which is the only form anyone can judge.
    /// Nobody has an opinion about 3.5 deviations.
    public func explanation(baseline: PersonalBaseline? = nil) -> String {
        switch (signal, scale) {
        case (.messageLength, .personal):
            if let characters = baseline?.lengthThreshold(at: threshold) {
                return "Longer than about \(characters) characters — long, for you"
            }
            return "Much longer than you usually write"
        case (.messageLength, .absolute):
            return "Longer than \(Int(threshold)) characters"
        case (.hostility, .absolute):
            return "Harsher than the examples you gave"
        case (.hostility, .personal):
            return "Harsher than you usually write"
        case (.hourOfDay, _):
            return "Between certain hours"
        case (.dayOfWeek, _):
            return "On certain days"
        case (.correctionRate, .personal):
            return "Deleting and retyping more than you usually do"
        case (.correctionRate, .absolute):
            return "More than \(Int(threshold)) corrections per 100 characters"
        case (.composeDuration, .personal):
            return "Spending longer on it than you usually do"
        case (.composeDuration, .absolute):
            return "Still writing after \(Int(threshold / 60)) minutes"
        }
    }

    private func formatted(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}

/// The whole editable configuration for one rule.
public struct RuleConfig: Codable, Equatable, Hashable, Sendable {

    /// The user's own words, verbatim. Never rewritten, and quoted by the nudge.
    public var describedAs: String
    public var watches: [Watch]
    public var hours: Interview.HourWindow?
    public var days: Set<Int>
    public var combine: Interview.Combine
    public var budget: Interview.Budget

    public init(describedAs: String = "", watches: [Watch] = [],
                hours: Interview.HourWindow? = nil, days: Set<Int> = [],
                combine: Interview.Combine = .all, budget: Interview.Budget = .monthly) {
        self.describedAs = describedAs
        self.watches = watches
        self.hours = hours
        self.days = days
        self.combine = combine
        self.budget = budget
    }

    public var enabledWatches: [Watch] { watches.filter(\.isEnabled) }

    /// Compile to the thing that actually runs.
    ///
    /// A config with nothing switched on compiles to `.never`, so emptying the
    /// settings screen switches the rule off rather than making it universal.
    public func compile() -> FlagRule {
        var parts: [FlagRule] = []

        for watch in enabledWatches {
            switch watch.signal {
            case .hourOfDay:
                guard let hours else { continue }
                let after = FlagRule.when(Condition(.hourOfDay, .absolute, .atLeast, Double(hours.start)))
                let before = FlagRule.when(Condition(.hourOfDay, .absolute, .atMost, Double(hours.end)))
                parts.append(hours.wrapsMidnight ? .any([after, before]) : .all([after, before]))
            case .dayOfWeek:
                guard !days.isEmpty else { continue }
                parts.append(.any(days.sorted().map {
                    .all([.when(Condition(.dayOfWeek, .absolute, .atLeast, Double($0))),
                          .when(Condition(.dayOfWeek, .absolute, .atMost, Double($0)))])
                }))
            default:
                parts.append(.when(watch.condition))
            }
        }

        guard !parts.isEmpty else { return .never }
        if parts.count == 1 { return parts[0] }
        return combine == .all ? .all(parts) : .any(parts)
    }

    /// Build the editable config from a finished interview.
    public static func from(_ state: Interview.State) -> RuleConfig {
        var watches: [Watch] = []
        for signal in SignalKind.allCases where state.signals.contains(signal) {
            // `?? .absolute`, and the difference is the whole bug. Harshness is
            // deliberately never given a level screen — its bar comes from the
            // examples someone pastes — so nothing ever writes `state.scales`
            // for it, and the old `?? .personal` therefore made EVERY harshness
            // watch personal-scale. There is no harshness baseline, so that
            // condition could never be evaluated and no nudge could ever fire.
            // The fallback belongs to signals nobody was asked about, and for
            // those the answerable scale is the absolute one.
            let scale = Interview.scaleIsMeaningful(for: signal)
                ? (state.scales[signal] ?? .absolute)
                : .absolute
            let threshold = state.thresholds[signal]
                ?? Interview.defaultThreshold(for: signal, scale: scale)
            watches.append(Watch(signal: signal, scale: scale, threshold: threshold))
        }
        return RuleConfig(describedAs: state.problem,
                          watches: watches,
                          hours: state.hours,
                          days: state.days,
                          combine: state.combine ?? .all,
                          budget: state.budget ?? .monthly)
    }

    /// Set a watch's threshold from what the user pasted, clamped into the range
    /// its own slider can express — so a calibrated value is always a value the
    /// settings screen can show and the user can move afterwards.
    public mutating func applyCalibration(_ result: PersonalCalibration.Result,
                                          to signal: SignalKind) {
        guard let index = watches.firstIndex(where: { $0.signal == signal }) else { return }
        let bounds = watches[index].range
        watches[index].threshold = min(max(result.threshold, bounds.lower), bounds.upper)
    }
}
