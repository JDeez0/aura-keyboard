//
//  ScriptedReflectionEngine.swift
//  AuraHost — Core/Reflection
//
//  The Phase-1 conversation. Templated, deterministic, on-device by definition, and
//  complete — it is not a placeholder waiting for the LLM.
//
//  Design constraints it works under:
//
//  • **The user's own words lead.** `rule.botMessage` is emitted verbatim as the first
//    thing Aura says. Aura's own copy is scaffolding around the user's sentence, never a
//    replacement for it. That is the personalization promise in `00-v1-scope.md` §G.
//
//  • **Claims language.** Every string here is checked against `docs/claims-language.md`.
//    Green only: notice / pause / breathe / reflect / you set this up. Nothing that
//    diagnoses, names a condition, implies treatment, or describes a psychological state.
//    Aura describes *typing behaviour and the user's own configuration*, never the user.
//
//  • **Determinism.** Selection is indexed off `transcript.count`, not randomness, so the
//    tests assert on exact strings and a user re-opening a reflection sees the same
//    conversation they left.
//
//  • **It admits when it is wrong.** The classifier's measured neutral false-positive
//    rate is 28.6% (`classifier/README.md`), so "Aura got this wrong" is a first-class
//    branch, not an edge case.
//

import Foundation
import AuraSignalKit

final class ScriptedReflectionEngine: ReflectionEngine {

    let kind: ReflectionEngineKind = .scripted
    let displayName = "Aura (built-in)"
    let isReady = true

    init() {}

    // MARK: Opening

    func opening(for context: ReflectionContext) async -> ReflectionMessage {
        var parts: [String] = []

        // 1. What just happened, in terms of the user's own rule.
        parts.append(openingLead(context))

        // 2. The user's own message. Verbatim.
        parts.append(context.rule.botMessage.value)

        // 3. What Aura did, and honestly whether it managed to do it.
        parts.append(outcomeLine(context))

        // 4. One question. Never more.
        parts.append(openingQuestion(context))

        return ReflectionMessage(
            speaker: .aura,
            text: UserAuthoredText(literal: parts.joined(separator: "\n\n")),
            at: context.now
        )
    }

    private func openingLead(_ context: ReflectionContext) -> String {
        let ruleName = context.rule.name.value
        let trigger = context.rule.trigger.userDescription.value

        if context.history.entriesForThisRule == 0 {
            return "This is “\(ruleName)” — the rule you set up for: \(trigger)."
        }
        if let last = context.history.lastEntryForThisRuleAt,
           context.now.timeIntervalSince(last) < 60 * 60 * 6 {
            return "“\(ruleName)” again — that's twice today. Same thing you described: \(trigger)."
        }
        return "“\(ruleName)” stepped in. That's the one you set up for: \(trigger)."
    }

    private func outcomeLine(_ context: ReflectionContext) -> String {
        switch context.outcome {
        case .lockoutApplied(let duration, let itemCount):
            let apps = itemCount == 1 ? "the app you picked" : "the \(itemCount) apps you picked"
            return "So \(apps) are on hold for \(duration.description). " +
                   "You can end it from here whenever you want — Aura won't argue."
        case .nudgeOnly(let reason):
            return reason.userFacingText
        case .endedEarly(let after):
            let minutes = max(1, Int(after / 60))
            return "You ended it after \(minutes) minute\(minutes == 1 ? "" : "s"). That's yours to decide."
        }
    }

    private func openingQuestion(_ context: ReflectionContext) -> String {
        let questions = [
            "What were you trying to say?",
            "What's the thing underneath it?",
            "If you send it in an hour instead, what changes?",
            "Who is this actually for — them, or you?",
            "What would you want to have said, tomorrow?"
        ]
        return questions[context.history.totalEntries % questions.count]
    }

    // MARK: Replies

    func reply(
        to message: UserAuthoredText,
        context: ReflectionContext,
        transcript: [ReflectionMessage]
    ) async -> ReflectionMessage {

        let intent = Intent.classify(message)
        let turn = transcript.filter { $0.speaker == .user }.count

        let text: String
        switch intent {
        case .misfire:
            text = misfireResponse(context)
        case .wantsOut:
            text = wantsOutResponse(context)
        case .asksWhy:
            text = whyResponse(context)
        case .agrees:
            text = pick(agreementResponses, turn)
        case .venting:
            text = pick(ventingResponses, turn)
        case .unclear:
            text = pick(openResponses, turn)
        }

        return ReflectionMessage(
            speaker: .aura,
            text: UserAuthoredText(literal: text),
            at: context.now
        )
    }

    private func misfireResponse(_ context: ReflectionContext) -> String {
        return "Then it got this one wrong, and that's worth knowing. " +
               "Tap “Aura got this wrong” at the top and it'll be counted. " +
               "If “\(context.rule.name.value)” keeps firing when it shouldn't, " +
               "turn its sensitivity down in Rules — you set the bar, not Aura."
    }

    private func wantsOutResponse(_ context: ReflectionContext) -> String {
        switch context.outcome {
        case .lockoutApplied:
            return "You can. “End lockout now” is at the top of this screen and it works " +
                   "immediately — no delay, no confirmation. You set this up for yourself; " +
                   "you're allowed to unset it."
        default:
            return "Nothing's locked — Aura only nudged. You're free to carry on whenever you want."
        }
    }

    /// The honesty here is load-bearing, which is why the wording changed with the schema.
    ///
    /// This used to say "what you were typing scored 91 … Aura doesn't keep what you
    /// typed — only that number." The claim was true and the number was the problem: a
    /// two-decimal score against a model shipped in the bundle is close to invertible
    /// (privacy audit B1). Now there is no number to quote, so the answer names the band
    /// and the setting instead — which is all the host has ever actually needed.
    private func whyResponse(_ context: ReflectionContext) -> String {
        let setting = context.rule.trigger.sensitivity.title
        let samples = context.digest.sampleCount
        return "Because of the rule you wrote. You set “\(context.rule.name.value)” to “\(setting)”, " +
               "and what you were typing came in \(context.digest.peakLevel.reflectionDescription) " +
               "on \(samples) check\(samples == 1 ? "" : "s") in a row. " +
               "Aura doesn't keep what you typed, or how heated it was — only which band it landed in. " +
               "If “\(setting)” is the wrong bar for you, change it in Rules."
    }

    private let agreementResponses = [
        "Good. Nothing has to happen in the next five minutes.",
        "That's the whole point of the pause — you get to choose from here.",
        "Then it did its job. What do you want to do with the time?"
    ]

    private let ventingResponses = [
        "Keep going if it helps. This stays on your phone — nobody sees it, including Aura's makers.",
        "Fair. Say the rest of it here instead of there.",
        "That sounds like it's been building. What's the part you'd actually want them to hear?"
    ]

    private let openResponses = [
        "Take your time. What's going on?",
        "Say more, or don't — either is fine.",
        "What would make the next ten minutes easier?"
    ]

    private func pick(_ options: [String], _ index: Int) -> String {
        options[abs(index) % options.count]
    }

    // MARK: Suggested replies

    func suggestedReplies(
        for context: ReflectionContext,
        transcript: [ReflectionMessage]
    ) -> [UserAuthoredText] {
        if transcript.filter({ $0.speaker == .user }).isEmpty {
            var chips = [
                UserAuthoredText(literal: "Why did this fire?"),
                UserAuthoredText(literal: "You got this one wrong")
            ]
            if context.outcome.didShield {
                chips.append(UserAuthoredText(literal: "I need that app now"))
            }
            chips.append(UserAuthoredText(literal: "Yeah, I needed the pause"))
            return chips
        }
        return [
            UserAuthoredText(literal: "That helps"),
            UserAuthoredText(literal: "You got this one wrong"),
            UserAuthoredText(literal: "I'm still annoyed")
        ]
    }

    // MARK: Intent

    /// A deliberately small keyword classifier over text the user typed **into Aura**.
    /// Not the escalation classifier, not applied to anything observed elsewhere.
    enum Intent: Equatable {
        case agrees
        case misfire
        case wantsOut
        case asksWhy
        case venting
        case unclear

        static func classify(_ message: UserAuthoredText) -> Intent {
            let text = message.value.lowercased()

            let misfireCues = ["wrong", "not angry", "wasn't angry", "false", "mistake",
                               "misfire", "shouldn't have", "nothing was wrong", "bad call"]
            if misfireCues.contains(where: text.contains) { return .misfire }

            let outCues = ["unlock", "let me in", "end it", "need that app", "open it",
                           "turn it off", "undo", "give me access"]
            if outCues.contains(where: text.contains) { return .wantsOut }

            let whyCues = ["why", "how come", "what triggered", "what did i", "explain", "how did you"]
            if whyCues.contains(where: text.contains) { return .asksWhy }

            let agreeCues = ["yeah", "yes", "true", "fair", "you're right", "youre right",
                             "needed", "thanks", "good call", "helps"]
            if agreeCues.contains(where: text.contains) { return .agrees }

            // Length is the only remaining signal worth using: a long reply is someone
            // getting it out, a short one is someone not engaging yet.
            return text.count >= 60 ? .venting : .unclear
        }
    }
}

/// Test double with fully scripted output.
final class FakeReflectionEngine: ReflectionEngine {

    let kind: ReflectionEngineKind
    let displayName = "Fake"
    var isReady: Bool

    var stubbedOpening = UserAuthoredText(literal: "opening")
    var stubbedReply = UserAuthoredText(literal: "reply")
    private(set) var openingCallCount = 0
    private(set) var receivedReplies: [UserAuthoredText] = []
    private(set) var receivedContexts: [ReflectionContext] = []

    init(kind: ReflectionEngineKind = .scripted, isReady: Bool = true) {
        self.kind = kind
        self.isReady = isReady
    }

    func opening(for context: ReflectionContext) async -> ReflectionMessage {
        openingCallCount += 1
        receivedContexts.append(context)
        return ReflectionMessage(speaker: .aura, text: stubbedOpening, at: context.now)
    }

    func reply(
        to message: UserAuthoredText,
        context: ReflectionContext,
        transcript: [ReflectionMessage]
    ) async -> ReflectionMessage {
        receivedReplies.append(message)
        receivedContexts.append(context)
        return ReflectionMessage(speaker: .aura, text: stubbedReply, at: context.now)
    }

    func suggestedReplies(
        for context: ReflectionContext,
        transcript: [ReflectionMessage]
    ) -> [UserAuthoredText] {
        [UserAuthoredText(literal: "chip")]
    }
}
