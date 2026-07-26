//
//  AppSelectionField.swift
//  AuraHost — Rules
//
//  The one place `FamilyActivityPicker` is presented. Compiled out entirely when the
//  Screen Time frameworks are unavailable, and replaced with an honest explanation
//  rather than a dead button.
//
//  Two API facts shape this view (both verified 2026-07):
//    • `familyActivityPicker(title:headerText:footerText:isPresented:selection:)` exists,
//      so Aura can put its own framing inside Apple's sheet.
//    • The picker returns opaque tokens. This view can display a *count* and nothing
//      else — it cannot list app names, and any design that assumes it can is wrong.
//      That is why the row below says "4 apps" rather than showing icons.
//

import SwiftUI

#if canImport(FamilyControls)
import FamilyControls
#endif

struct AppSelectionField: View {

    @Binding var selection: AppSelection
    @EnvironmentObject private var model: AppModel

    var body: some View {
        #if canImport(FamilyControls) && !AURA_NO_SCREENTIME
        FamilyControlsSelectionField(selection: $selection, isEnabled: model.shieldAvailability.isAvailable)
        #else
        UnavailableSelectionField()
        #endif
    }
}

#if canImport(FamilyControls) && !AURA_NO_SCREENTIME
private struct FamilyControlsSelectionField: View {

    @Binding var selection: AppSelection
    let isEnabled: Bool

    @State private var isPresented = false
    @State private var picked = FamilyActivitySelection()
    @State private var bridgeError: String?

    var body: some View {
        Group {
            Button {
                picked = selection.familyActivitySelection()
                isPresented = true
            } label: {
                LabeledContent("Apps to hold") {
                    Text(summary)
                        .foregroundStyle(selection.isEmpty ? .secondary : .primary)
                }
            }
            .disabled(!isEnabled)

            Text("Pick the specific apps you reach for when you're escalating. Whole categories aren't allowed — a category can contain something you'd need.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if !selection.isEmpty {
                Button("Clear selection", role: .destructive) {
                    selection = .empty
                }
            }

            if !isEnabled {
                Text("Screen Time access is off, so app locking is unavailable. This rule will nudge and notify instead.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let bridgeError {
                Text(bridgeError)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        // The minimal modifier, on purpose. A `title:headerText:footerText:` overload
        // also exists, but the framing copy lives in Aura's own UI above the button
        // where it can be reviewed against `docs/claims-language.md` alongside the rest.
        .familyActivityPicker(isPresented: $isPresented, selection: $picked)
        .onChange(of: picked) { _, newValue in
            do {
                selection = try AppSelection(familyActivitySelection: newValue)
                bridgeError = nil
            } catch {
                bridgeError = "iOS returned a selection Aura couldn't store. Try picking again."
            }
        }
    }

    /// A count. iOS does not tell the app what was picked, so nothing richer is honest.
    private var summary: String {
        if selection.isEmpty { return "None" }
        let apps = selection.applicationTokens.count
        let domains = selection.webDomainTokens.count
        var parts: [String] = []
        if apps > 0 { parts.append("\(apps) app\(apps == 1 ? "" : "s")") }
        if domains > 0 { parts.append("\(domains) site\(domains == 1 ? "" : "s")") }
        return parts.joined(separator: ", ")
    }
}
#endif

private struct UnavailableSelectionField: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent("Apps to hold") {
                Text("Unavailable")
                    .foregroundStyle(.secondary)
            }
            Text("App locking isn't in this build yet. Rules still work — Aura will nudge you in the keyboard and send a notification.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
