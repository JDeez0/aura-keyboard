//
//  RuleListView.swift
//  AuraHost — Rules
//

import SwiftUI

struct RuleListView: View {

    @EnvironmentObject private var model: AppModel
    @State private var editing: Rule?
    @State private var isCreating = false

    var body: some View {
        NavigationStack {
            List {
                if model.document.rules.isEmpty {
                    ContentUnavailableView {
                        Label("No rules yet", systemImage: "slider.horizontal.3")
                    } description: {
                        Text("A rule says: when this happens, hold these apps for this long, and say this to me.")
                    } actions: {
                        Button("Create your first rule") { isCreating = true }
                            .buttonStyle(.borderedProminent)
                    }
                }

                ForEach(model.document.rules) { rule in
                    Button {
                        editing = rule
                    } label: {
                        RuleSummaryCard(rule: rule)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) {
                            model.deleteRule(id: rule.id)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        Button {
                            model.setRuleEnabled(id: rule.id, enabled: !rule.isEnabled)
                        } label: {
                            Label(rule.isEnabled ? "Turn off" : "Turn on",
                                  systemImage: rule.isEnabled ? "pause" : "play")
                        }
                    }
                }
            }
            .navigationTitle("Rules")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isCreating = true
                    } label: {
                        Label("New rule", systemImage: "plus")
                    }
                }
            }
            .sheet(item: $editing) { rule in
                NavigationStack {
                    RuleEditorView(rule: rule) { saved in
                        model.upsert(saved)
                        editing = nil
                    }
                }
            }
            .sheet(isPresented: $isCreating) {
                NavigationStack {
                    RuleEditorView(rule: model.newRuleDraft()) { saved in
                        model.upsert(saved)
                        isCreating = false
                    }
                }
            }
        }
    }
}

struct RuleSummaryCard: View {

    let rule: Rule

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(rule.name.value)
                    .font(.headline)
                Spacer()
                if !rule.isEnabled {
                    Text("Off")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                }
            }

            Text(rule.trigger.userDescription.value)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            // The rule as one sentence — the mental model the scope doc asks for.
            Text(sentence)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var sentence: String {
        let apps = rule.shield.apps.isEmpty
            ? "nudge only"
            : "hold \(rule.shield.apps.shieldedItemCount) app\(rule.shield.apps.shieldedItemCount == 1 ? "" : "s") for \(rule.shield.duration.description)"
        return "\(rule.trigger.sensitivity.title) · \(apps)"
    }
}
