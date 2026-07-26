//
//  InsightsView.swift
//  AuraHost — Insights
//
//  Counts. The tab is called "Counts" rather than "Insights" on purpose — an "insight"
//  implies Aura has understood something about the person, and it has not. It has a
//  tally. `planning/00-v1-scope.md` §B-6 defers the real dashboard to Phase 2.
//

import SwiftUI

struct InsightsView: View {

    @EnvironmentObject private var model: AppModel

    private var insights: Insights { model.insights }

    var body: some View {
        NavigationStack {
            List {
                if !insights.hasAnything {
                    ContentUnavailableView(
                        "Nothing to count yet",
                        systemImage: "chart.bar",
                        description: Text("Once a rule steps in, the tallies show up here.")
                    )
                }

                if insights.hasAnything {
                    Section("This week") {
                        LabeledContent("Times a rule stepped in", value: "\(insights.thisWeek)")
                        LabeledContent("Last week", value: "\(insights.lastWeek)")
                    }

                    Section("All time") {
                        LabeledContent("Total", value: "\(insights.totalReflections)")
                        LabeledContent("Apps were held", value: "\(insights.lockoutsApplied)")
                        LabeledContent("Nudge only", value: "\(insights.nudgeOnly)")
                        LabeledContent("You ended early", value: "\(insights.endedEarly)")
                        LabeledContent("You marked wrong", value: "\(insights.markedMisfire)")
                    }

                    if let note = insights.misfireNote {
                        Section {
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Section("By rule") {
                        ForEach(insights.perRule) { row in
                            LabeledContent(row.name.value, value: "\(row.count)")
                        }
                    }

                    Section {
                        HourHistogram(counts: insights.byHour)
                    } header: {
                        Text("By hour")
                    } footer: {
                        Text("A tally of when rules stepped in. Aura doesn't draw conclusions from it — that's yours to do.")
                    }
                }
            }
            .navigationTitle("Counts")
        }
    }
}

/// Bars, no axis labels beyond the four anchors, no colour encoding. A histogram of
/// counts should look like a histogram of counts.
struct HourHistogram: View {

    let counts: [Int]

    private var maxCount: Int { max(counts.max() ?? 1, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(counts.enumerated()), id: \.offset) { hour, count in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(count == 0 ? Color.secondary.opacity(0.12) : Color.accentColor.opacity(0.7))
                        .frame(height: barHeight(count))
                        .accessibilityLabel("\(hour) o'clock: \(count)")
                }
            }
            .frame(height: 64, alignment: .bottom)

            HStack {
                Text("12am").font(.caption2)
                Spacer()
                Text("6am").font(.caption2)
                Spacer()
                Text("12pm").font(.caption2)
                Spacer()
                Text("6pm").font(.caption2)
                Spacer()
                Text("12am").font(.caption2)
            }
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func barHeight(_ count: Int) -> CGFloat {
        guard count > 0 else { return 3 }
        return max(6, CGFloat(count) / CGFloat(maxCount) * 64)
    }
}
