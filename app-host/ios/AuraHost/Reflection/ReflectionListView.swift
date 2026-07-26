//
//  ReflectionListView.swift
//  AuraHost — Reflection
//
//  History. Derived signals plus the user's own words — there is nothing else to show,
//  because there is nothing else stored.
//

import SwiftUI

struct ReflectionListView: View {

    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                if model.document.reflections.isEmpty {
                    ContentUnavailableView(
                        "Nothing yet",
                        systemImage: "text.bubble",
                        description: Text("When a rule steps in, the conversation shows up here.")
                    )
                }

                ForEach(model.document.reflections.reversed()) { entry in
                    NavigationLink {
                        ReflectionDetailView(entryID: entry.id)
                    } label: {
                        ReflectionRow(entry: entry)
                    }
                }
            }
            .navigationTitle("Reflections")
            .navigationDestination(item: $model.latestEntryID) { id in
                ReflectionDetailView(entryID: id)
            }
        }
    }
}

struct ReflectionRow: View {

    let entry: ReflectionEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(entry.ruleNameSnapshot.value)
                    .font(.headline)
                Spacer()
                Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(outcomeText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if entry.markedAsMisfire {
                Label("You marked this wrong", systemImage: "hand.thumbsdown")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var outcomeText: String {
        switch entry.outcome {
        case .lockoutApplied(let duration, let count):
            return "Held \(count) app\(count == 1 ? "" : "s") for \(duration.description)"
        case .nudgeOnly:
            return "Nudge only"
        case .endedEarly(let after):
            return "Ended after \(max(1, Int(after / 60))) min"
        }
    }
}
