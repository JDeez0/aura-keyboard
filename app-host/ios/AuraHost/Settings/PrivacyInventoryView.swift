//
//  PrivacyInventoryView.swift
//  AuraHost — Settings
//
//  The in-app version of the inventory table in `pre-flight/03-privacy-posture.md`.
//  That doc names this table as the single source of truth for the App Store privacy
//  label and the "what we store" page — so this screen and that table must not drift.
//

import SwiftUI

struct PrivacyInventoryView: View {

    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            Section {
                Text("Aura analyses your typing on this phone, in memory, and never stores, uploads or transmits the words you type.")
                    .font(.callout)
            }

            Section("Kept on this phone") {
                ForEach(OnboardingCopy.privacyInventory.filter(\.kept)) { row in
                    InventoryRow(row: row)
                }
            }

            Section("Never kept, anywhere") {
                ForEach(OnboardingCopy.privacyInventory.filter { !$0.kept }) { row in
                    InventoryRow(row: row)
                }
            }

            Section {
                Text("Aura has no account, no server, and makes no network requests. There is nothing to breach, because there is nothing stored off this device.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Off the device")
            }

            Section {
                Text("How it's enforced")
                    .font(.headline)
                Text("""
                The message Aura's keyboard sends to Aura's app has no text field. Every \
                value on it is a number, a date, or a short identifier that can't contain \
                spaces or sentences. If a message arrives with any other field, the app \
                rejects it and records the rejection — you can see the count in \
                Diagnostics.

                This is a property of the code, not a policy. It doesn't depend on anyone \
                keeping a promise.
                """)
                .font(.footnote)
                .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Signals rejected so far", value: "\(model.document.ingestion.totalRejected)")
                NavigationLink("Diagnostics") { DiagnosticsView() }
            }
        }
        .navigationTitle("What Aura keeps")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct InventoryRow: View {
    let row: OnboardingCopy.PrivacyRow

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: row.kept ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(row.kept ? Color.accentColor : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.item).font(.body.weight(.medium))
                Text(row.detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
