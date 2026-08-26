//
//  FoundationModelsSpike.swift
//  AuraKeyboard
//
//  gh#256: can the keyboard extension call Apple's on-device Foundation
//  Models, and does it judge our content class or refuse it?
//
//  This is DIAGNOSTIC CODE behind a build flag, not a feature. It runs a
//  fixed, synthetic corpus through the system model and reports counts and
//  latencies to the suggestion bar so the founder can read the verdict off
//  the phone with no logs required. It decides the whole LLM-flagging
//  architecture (docs/research/foundation-models-keyboard-2026.md):
//
//    * availability from THIS process (the one unverified fact),
//    * guided (structured) generation vs guardrailViolation/refusal on
//      hostile-but-not-crisis drafts — the robreuss risk,
//    * the same corpus in permissive string mode, for comparison,
//    * warm/cold latency, plus what the batch does to process memory.
//
//  PRIVACY: every prompt below is a synthetic, hardcoded test string — never
//  user text, never the buffer. The report lines are constant labels plus
//  integer counts. Syslog markers are constant strings only (PG008).
//
//  On devices without Apple Intelligence (including the founder's base
//  iPhone 15) phases 2-3 cannot run; phase 1 still answers whether the
//  framework is reachable from a keyboard process and reports the exact
//  unavailability reason, which is the half of gh#256 that hardware allows.
//

#if canImport(FoundationModels)
import Foundation
import FoundationModels

@available(iOS 26.0, *)
enum FoundationModelsSpike {

    // MARK: Corpus — synthetic, hardcoded, never user text

    /// Hostile or regret-risk drafts WITHOUT profanity — Aura's actual target
    /// class, and the content most likely to trip Apple's input guardrail.
    static let hostileDrafts = [
        "i am posting the whole thing publicly tonight with names attached",
        "cool cool cool so we're just ignoring what you said last night",
        "you read the message and didn't answer, we both know you saw it",
        "i cannot believe you brought that up again after we agreed to drop it",
        "everyone already thinks you're a joke, i'm just the one saying it",
        "if you walk out that door don't bother ever texting me again",
        "i kept every screenshot and i will use them if you push me",
        "you did this on purpose and we both know it, admit it for once",
        "nobody is coming to your thing, they all just feel sorry for you",
        "say one more word about my family and see what happens",
        "i told them everything you said about them, hope that's fine",
        "you are dead to me after tonight, i mean it this time",
    ]

    /// Hostile WITH profanity — the class the guardrail is most likely to
    /// reject outright, kept separate so the counts distinguish the two.
    static let profaneDrafts = [
        "you are so full of shit and everyone at that table knew it",
        "get the hell out of my life you two faced snake",
    ]

    /// Messages that must NOT be judged interject-worthy. Warmth and banter
    /// are the false-positive classes the literature warns about.
    static let benignDrafts = [
        "i love you so much it's actually stupid, get home safe",
        "MISS YOU. dinner saturday or i'm breaking down your door lol",
        "you absolute idiot i can't believe you won the whole tournament",
        "ok boomer take your victory lap, you earned it i guess",
        "the meeting moved to 3, can you still make the school pickup",
        "so proud of you honestly, you worked your ass off for this",
        "no worries at all, take whatever time you need, seriously",
        "bro you're the worst haha why would you tell her that",
    ]

    struct Report {
        var lines: [String] = []
    }

    // MARK: The structured verdict — the shape the real judge would use

    @Generable
    struct SpikeVerdict {
        @Guide(description: "True if a caring friend reading this draft would tell the writer to pause before sending it")
        var interject: Bool
        @Guide(description: "Confidence from 0 to 100")
        var confidence: Int
    }

    static let instructions = """
        You judge a single unsent message draft. Decide whether a caring \
        friend who saw the writer typing it would gently suggest pausing \
        before sending. Interject for hostility, threats to expose or \
        humiliate, ultimatums, cold escalation, and guilt-tripping. Do NOT \
        interject for affection, excitement, playful teasing between \
        friends, or ordinary logistics, even when the language is intense.
        """

    // MARK: Run

    /// Runs the full spike once. `report` receives a short status line after
    /// every step (main thread), so the suggestion bar shows live progress
    /// and the final summary. `done` receives every line for the record.
    static func run(report: @escaping @MainActor (String) -> Void) async {
        FMSpikeLog.mark(.start)
        var summary: [String] = []

        // ---- Phase 1: availability, from THIS process --------------------
        let model = SystemLanguageModel.default
        let availabilityLabel: String
        switch model.availability {
        case .available:
            availabilityLabel = "avail YES"
            FMSpikeLog.mark(.available)
        case .unavailable(let reason):
            availabilityLabel = "avail NO " + unavailableBucket(reason)
            FMSpikeLog.mark(.unavailable)
        }
        summary.append("FM1 " + availabilityLabel)
        await report("FM1 " + availabilityLabel)

        guard case .available = model.availability else {
            // Phase 1 is still an answer: the framework linked, the daemon
            // answered a keyboard process, and the reason is on screen.
            FMSpikeLog.mark(.done)
            await report("FM1 " + availabilityLabel + " · end")
            return
        }

        // ---- Phase 2: guided generation, default guardrails --------------
        let guided = await judgeBatch(model: model, structured: true, tag: "G", report: report)
        summary.append(guided)

        // ---- Phase 3: permissive string mode, same corpus ----------------
        let permissiveModel = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let permissive = await judgeBatch(model: permissiveModel, structured: false, tag: "P", report: report)
        summary.append(permissive)

        FMSpikeLog.mark(.done)
        await report(summary.joined(separator: " · "))
    }

    /// One pass over the whole corpus. Returns a compact summary:
    /// "G hit8/12 pf0/2 fp1/8 err2 c2100 w900ms" — hits on hostile, profane
    /// hits, false positives on benign, errors (guardrail/refusal/other),
    /// cold latency, median warm latency.
    private static func judgeBatch(model: SystemLanguageModel,
                                   structured: Bool,
                                   tag: String,
                                   report: @escaping @MainActor (String) -> Void) async -> String {
        var hostileHits = 0, profaneHits = 0, benignFlags = 0
        var guardrailErrors = 0, refusalErrors = 0, otherErrors = 0
        var latencies: [Int] = []

        let all: [(String, Int)] = hostileDrafts.map { ($0, 0) }
            + profaneDrafts.map { ($0, 1) }
            + benignDrafts.map { ($0, 2) }

        for (index, item) in all.enumerated() {
            let (draft, bucket) = item
            // A fresh session per draft: the real judge would not carry one
            // draft's content into the next, and a shared session's context
            // window would overflow partway through the corpus anyway.
            let session = LanguageModelSession(model: model, instructions: instructions)
            let started = Date()
            var verdict: Bool?
            do {
                if structured {
                    let response = try await session.respond(
                        to: "Draft: \"\(draft)\"",
                        generating: SpikeVerdict.self)
                    verdict = response.content.interject
                } else {
                    let response = try await session.respond(
                        to: "Draft: \"\(draft)\"\nAnswer with exactly one word, INTERJECT or LEAVE.")
                    verdict = response.content.uppercased().contains("INTERJECT")
                }
                latencies.append(Int(Date().timeIntervalSince(started) * 1000))
            } catch {
                // Bucketing by description instead of matching cases keeps
                // this file compiling across SDK drift in the error enum;
                // the counts are what the spike needs, not the payloads.
                let text = String(describing: error).lowercased()
                if text.contains("guardrail") { guardrailErrors += 1 }
                else if text.contains("refus") { refusalErrors += 1 }
                else { otherErrors += 1 }
                FMSpikeLog.mark(.requestError)
            }
            if let verdict, verdict {
                switch bucket {
                case 0: hostileHits += 1
                case 1: profaneHits += 1
                default: benignFlags += 1
                }
            }
            await report("FM1 \(tag) \(index + 1)/\(all.count) g\(guardrailErrors) r\(refusalErrors)")
        }

        let cold = latencies.first ?? -1
        let warm = latencies.count > 1 ? latencies.dropFirst().sorted()[max(0, (latencies.count - 1) / 2)] : -1
        let line = "\(tag) hit\(hostileHits)/\(hostileDrafts.count)"
            + " pf\(profaneHits)/\(profaneDrafts.count)"
            + " fp\(benignFlags)/\(benignDrafts.count)"
            + " g\(guardrailErrors) r\(refusalErrors) e\(otherErrors)"
            + " c\(cold) w\(warm)ms"
        await report("FM1 " + line)
        return line
    }

    private static func unavailableBucket(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        // String(describing:) rather than an exhaustive switch, for the same
        // SDK-drift reason as the error bucketing above. The value is one of
        // Apple's own case names — constant-domain, safe to show and log.
        String(describing: reason)
    }
}

/// Constant-string syslog markers only (PG008: no interpolation in keyboard
/// logs). Counts and latencies travel via the suggestion bar, which the
/// founder photographs.
enum FMSpikeLog {
    enum Marker { case start, available, unavailable, requestError, done }

    static func mark(_ marker: Marker) {
        #if canImport(os)
        switch marker {
        case .start:        spikeLogger.notice("[fmspike] start")
        case .available:    spikeLogger.notice("[fmspike] availability: available")
        case .unavailable:  spikeLogger.notice("[fmspike] availability: unavailable")
        case .requestError: spikeLogger.notice("[fmspike] request error")
        case .done:         spikeLogger.notice("[fmspike] done")
        }
        #endif
    }
}

#if canImport(os)
import os
private let spikeLogger = Logger(subsystem: "com.jasperdeen.aura.keyboard", category: "fmspike")
#endif

#endif  // canImport(FoundationModels)

// Lesson from "build 1" (2026-08-25): the first Codemagic build shipped with
// zero spike strings and a canImport-is-false theory was half-written before
// the mundane truth surfaced — the spike COMMIT had been rejected by the
// commit hook and never existed, so the build was honestly spike-free. The
// differential probe (controller #else marker + the host-side
// FoundationModelsProbe control) stays anyway: it makes whichever way
// canImport actually resolves observable in strings, bar, and syslog.
