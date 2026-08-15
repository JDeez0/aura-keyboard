//
//  ExampleScorer.swift
//  AuraHost — Core
//
//  Scores the example messages a user pastes during setup, so their own bar can
//  be measured instead of guessed.
//
//  WHY THE HOST NEEDS A CLASSIFIER AT ALL
//  --------------------------------------
//  It did not, until the interview started asking for examples. Those messages
//  were being collected and then read by nothing: `applyCalibration` existed and
//  had no caller, so the hostility threshold stayed at its shipped default and
//  pasting had no effect whatsoever. Someone would hand Aura the three messages
//  that define their limit and change nothing.
//
//  WHERE THE MODEL COMES FROM
//  --------------------------
//  The app bundle CONTAINS the keyboard extension, so the host can read the
//  extension's copy of `nb_v0.json` directly rather than shipping a second one.
//  That matters beyond the 700KB: two copies is two things to keep in step, and
//  a model that has drifted between the screen where the user set their bar and
//  the keyboard that enforces it would be silently, unfixably wrong.
//
//  If the extension is missing — which on a healthy install it cannot be — this
//  returns nil and the caller keeps the default threshold. Never a crash, and
//  never a fabricated score.
//

import Foundation
import AuraClassifierKit
import AuraSignalKit

enum ExampleScorer {

    /// The model, loaded from the embedded keyboard extension's bundle.
    static func loadClassifier() -> AuraClassifier? {
        guard let plugins = Bundle.main.builtInPlugInsURL else { return nil }
        let appex = plugins.appendingPathComponent("AuraKeyboard.appex")
        guard let bundle = Bundle(url: appex),
              let url = bundle.url(forResource: "nb_v0", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? AuraClassifier(data: data)
    }

    /// Turn pasted messages into a threshold and fold it into the config.
    ///
    /// Returns what happened so the interview can say it out loud — a
    /// calibration the user cannot see the result of is indistinguishable from
    /// one that did not run, which is the state this whole file exists to end.
    @discardableResult
    static func calibrate(_ config: inout RuleConfig,
                          from messages: [String],
                          classifier: AuraClassifier? = nil) -> PersonalCalibration.Result? {
        let usable = messages
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 8 }
        guard !usable.isEmpty else { return nil }
        guard let model = classifier ?? loadClassifier() else { return nil }

        let scores = usable.map { model.score(text: $0) }
        guard let result = PersonalCalibration.threshold(regretted: scores,
                                                         budget: config.budget) else {
            return nil
        }
        config.applyCalibration(result, to: .hostility)
        return result
    }
}
