//
//  DiagnosticsView.swift
//  AuraHost — Settings
//
//  The privacy tripwire, made visible to the user rather than buried in a log.
//
//  If the keyboard ever sends the host app a field the host does not recognise, the
//  signal is rejected (see `Core/Bridge/SignalStore.swift`) and it is counted here. A
//  non-zero "unexpected field" count is the single most important number in this app:
//  it means a keyboard build tried to send something new, and the host refused it.
//
//  This screen deliberately shows a *sanitized field name and nothing else*. Displaying
//  the rejected value would re-import exactly the data the rejection existed to keep out.
//

import SwiftUI
import AuraSignalKit

struct DiagnosticsView: View {

    @EnvironmentObject private var model: AppModel

    private var ingestion: IngestionState { model.document.ingestion }

    var body: some View {
        Form {
            Section {
                LabeledContent("Signals accepted", value: "\(ingestion.totalAccepted)")
                LabeledContent("Signals rejected", value: "\(ingestion.totalRejected)")
                if let watermark = ingestion.watermark {
                    LabeledContent("Newest signal", value: watermark.formatted(date: .abbreviated, time: .standard))
                }
            } header: {
                Text("Keyboard → app")
            } footer: {
                Text("Aura's keyboard sends a score, a timestamp and a character count. Anything else is rejected before it is stored.")
            }

            if ingestion.hasUnexpectedFieldRejections {
                Section {
                    Label(
                        "The keyboard sent a field Aura doesn't recognise. Aura threw it away rather than storing it.",
                        systemImage: "exclamationmark.shield"
                    )
                    .foregroundStyle(.orange)
                } header: {
                    Text("Attention")
                }
            }

            if !ingestion.recentRejections.isEmpty {
                Section("Recent rejections") {
                    ForEach(Array(ingestion.recentRejections.reversed().enumerated()), id: \.offset) { _, rejection in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label(for: rejection.reason))
                                .font(.subheadline)
                            HStack {
                                if let field = rejection.field {
                                    Text("field: \(field)")
                                }
                                Spacer()
                                Text(rejection.at.formatted(date: .abbreviated, time: .shortened))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Storage") {
                LabeledContent("Document version", value: "\(model.document.version)")
                LabeledContent("Loaded", value: loadOutcomeText)
                LabeledContent("Reflections", value: "\(model.document.reflections.count) of \(AuraDocument.maxReflectionEntries)")
            }

            Section("Screen Time") {
                LabeledContent("Status", value: model.shieldAvailability.isAvailable ? "Available" : "Unavailable")
                LabeledContent("Active lockouts", value: "\(model.activeLockouts.count)")
                LabeledContent("Slot pool", value: "\(AppGroup.StoreName.poolSize)")
            }
        }
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func label(for reason: SignalRejection.Reason) -> String {
        switch reason {
        case .unexpectedField:         return "Unexpected field — rejected"
        case .missingField:            return "Missing required field"
        case .malformedValue:          return "Value out of range or wrong type"
        case .unsupportedSchemaVersion:return "Newer keyboard format"
        case .notAnObject:             return "Malformed payload"
        case .undecodable:             return "Could not decode"
        }
    }

    private var loadOutcomeText: String {
        switch model.loadOutcome {
        case .freshInstall:                     return "Fresh install"
        case .loaded:                           return "OK"
        case .migrated(let from, let to):       return "Migrated v\(from) → v\(to)"
        case .recoveredFromCorruption(let why): return "Recovered (\(why))"
        case .refusedFutureVersion(let f, let s): return "Refused v\(f) (supports v\(s))"
        }
    }
}
