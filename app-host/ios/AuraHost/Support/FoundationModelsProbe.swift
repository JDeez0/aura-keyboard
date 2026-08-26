//
//  FoundationModelsProbe.swift
//  AuraHost
//
//  gh#256, host-side half of the differential probe. The keyboard build
//  compiled its Foundation Models spike to NOTHING (no strings, no framework
//  load command) on an SDK that certainly contains the framework — the
//  leading theory is that the module cannot be imported in app-extension
//  targets. This file is the control: the HOST app is a full application, so
//  if the module imports here and not there, the difference is the extension
//  context, settled.
//
//  It also runs the runtime half that hardware allows on the founder's base
//  iPhone 15 (not Apple-Intelligence eligible): availability plus the exact
//  unavailable reason — and on any eligible device it would run one guided
//  judgment as a smoke test. Everything logged is a constant label or an
//  Apple-defined case name; the one prompt is a hardcoded synthetic string.
//
//  DIAGNOSTIC. Remove with the spike once gh#256 is answered.
//

import Foundation
import OSLog

private let probeLog = Logger(subsystem: "com.jasperdeen.aura", category: "fmprobe")

enum FoundationModelsProbe {

    /// Called once from app start. Never throws, never blocks launch.
    static func run() {
        #if canImport(FoundationModels)
        probeLog.notice("[fmprobe] canImport(FoundationModels) TRUE in host app")
        if #available(iOS 26.0, *) {
            Task.detached(priority: .utility) { await probeAvailability() }
        } else {
            probeLog.notice("[fmprobe] iOS below 26, no runtime probe")
        }
        #else
        probeLog.notice("[fmprobe] canImport(FoundationModels) FALSE in host app")
        #endif
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func probeAvailability() async {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            probeLog.notice("[fmprobe] availability: available")
            await smokeTestOneJudgment(model: model)
        case .unavailable(let reason):
            // Apple's own case name — constant-domain, safe to log publicly.
            let name = String(describing: reason)
            probeLog.notice("[fmprobe] availability: unavailable reason=\(name, privacy: .public)")
        }
    }

    /// One guided judgment on one synthetic draft — proves the whole path
    /// (session, structured output, guardrails on mild hostility) on any
    /// eligible device this build ever reaches.
    @available(iOS 26.0, *)
    private static func smokeTestOneJudgment(model: SystemLanguageModel) async {
        let session = LanguageModelSession(
            model: model,
            instructions: "Answer with one word, INTERJECT or LEAVE: would a caring friend tell the writer to pause before sending this message?")
        let started = Date()
        do {
            let response = try await session.respond(
                to: "Draft: \"i kept every screenshot and i will use them if you push me\"")
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            let interject = response.content.uppercased().contains("INTERJECT")
            probeLog.notice("[fmprobe] smoke ok interject=\(interject, privacy: .public) ms=\(ms, privacy: .public)")
        } catch {
            let bucket = String(describing: error).lowercased()
            let kind = bucket.contains("guardrail") ? "guardrail"
                : bucket.contains("refus") ? "refusal" : "other"
            probeLog.notice("[fmprobe] smoke error kind=\(kind, privacy: .public)")
        }
    }
    #endif
}

#if canImport(FoundationModels)
import FoundationModels
#endif
