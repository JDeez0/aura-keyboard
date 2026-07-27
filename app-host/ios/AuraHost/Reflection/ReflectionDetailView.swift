//
//  ReflectionDetailView.swift
//  AuraHost — Reflection
//
//  The conversation surface. Backed by `ReflectionEngine`, so it is identical whether
//  the scripted engine or an on-device model is behind it — that is the point of the
//  protocol seam described in `Core/Reflection/ReflectionEngine.swift`.
//

import SwiftUI
import AuraSignalKit

struct ReflectionDetailView: View {

    @EnvironmentObject private var model: AppModel
    let entryID: UUID

    @State private var composing = ""
    @State private var isSending = false
    @State private var crisisCard: CrisisCard?
    @FocusState private var isComposerFocused: Bool

    private var entry: ReflectionEntry? { model.entry(id: entryID) }

    var body: some View {
        Group {
            if let entry {
                content(entry)
            } else {
                ContentUnavailableView("This reflection is gone", systemImage: "questionmark.circle")
            }
        }
        .navigationTitle(entry?.ruleNameSnapshot.value ?? "Reflection")
        .navigationBarTitleDisplayMode(.inline)
        // The card is never written into `entry`/`document` — see AppModel.send.
        // It exists only for the duration this sheet is on screen.
        .sheet(isPresented: Binding(
            get: { crisisCard != nil },
            set: { if !$0 { crisisCard = nil } }
        )) {
            if let crisisCard {
                CrisisCardSheet(card: crisisCard) { self.crisisCard = nil }
            }
        }
    }

    @ViewBuilder
    private func content(_ entry: ReflectionEntry) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        header(entry)

                        ForEach(entry.transcript) { message in
                            MessageBubble(message: message)
                                .id(message.id)
                        }

                        suggestionChips(entry)
                    }
                    .padding()
                }
                .onChange(of: entry.transcript.count) { _, _ in
                    if let last = entry.transcript.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }

            composer
        }
    }

    @ViewBuilder
    private func header(_ entry: ReflectionEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let lockout = model.activeLockouts.first(where: { $0.reflectionEntryID == entry.id }) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Holding \(lockout.itemCount) app\(lockout.itemCount == 1 ? "" : "s") until \(lockout.expiresAt.formatted(date: .omitted, time: .shortened))")
                        .font(.subheadline)
                    // Unconditional. No confirmation dialog, by design.
                    Button("End lockout now") {
                        Task { await model.endLockout(id: lockout.id) }
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.12)))
            }

            // The derived facts, in full. Everything Aura knows is on this card; there
            // is no hidden layer, which is the claim the privacy posture makes.
            DisclosureGroup("What Aura actually has") {
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent("Escalation", value: entry.digest.peakLevel.reflectionDescription)
                    LabeledContent("Your threshold", value: String(format: "%.2f", thresholdText(entry)))
                    LabeledContent("Elevated checks", value: "\(entry.digest.sampleCount)")
                    LabeledContent("Message length", value: entry.digest.lengthBucketAtPeak.reflectionDescription)
                    LabeledContent("Model", value: entry.digest.source.rawValue)
                    Text("Not stored: the message, who it was to, or which app you were in.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
                .font(.footnote)
            }

            Toggle("Aura got this wrong", isOn: Binding(
                get: { entry.markedAsMisfire },
                set: { model.markMisfire($0, on: entry.id) }
            ))
            .font(.subheadline)
        }
    }

    private func thresholdText(_ entry: ReflectionEntry) -> Double {
        model.document.rule(id: entry.ruleID)?.trigger.effectiveThreshold ?? 0
    }

    @ViewBuilder
    private func suggestionChips(_ entry: ReflectionEntry) -> some View {
        let chips = model.suggestedReplies(for: entry)
        if !chips.isEmpty && !isSending {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                        Button(chip.value) {
                            Task { await send(chip) }
                        }
                        .buttonStyle(.bordered)
                        .font(.footnote)
                    }
                }
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Say something", text: $composing, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...4)
                .focused($isComposerFocused)

            Button {
                guard let message = UserAuthoredText(truncating: composing) else { return }
                composing = ""
                Task { await send(message) }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
            }
            .disabled(composing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
            .accessibilityLabel("Send")
        }
        .padding()
        .background(.bar)
    }

    private func send(_ message: UserAuthoredText) async {
        isSending = true
        crisisCard = await model.send(message: message, in: entryID)
        isSending = false
    }
}

/// G2 — presents the static card and nothing else. No text field, no way to
/// reply to it, no persistence of the fact it was shown (`CrisisCard.swift`).
struct CrisisCardSheet: View {

    let card: CrisisCard
    let onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(card.title).font(.title2.bold())
                    Text(card.body).font(.body)

                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(card.resources) { resource in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(resource.name).font(.headline)
                                Text(resource.contact).font(.subheadline)
                            }
                        }
                    }
                    .padding(.vertical, 8)

                    Text(card.disableHint)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(card.dismissTitle, action: onDismiss)
                }
            }
        }
    }
}

struct MessageBubble: View {

    let message: ReflectionMessage

    var body: some View {
        HStack {
            if message.speaker == .user { Spacer(minLength: 40) }
            Text(message.text.value)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(message.speaker == .aura
                              ? Color.secondary.opacity(0.14)
                              : Color.accentColor.opacity(0.18))
                )
                .frame(maxWidth: .infinity, alignment: message.speaker == .aura ? .leading : .trailing)
            if message.speaker == .aura { Spacer(minLength: 40) }
        }
        .accessibilityLabel("\(message.speaker == .aura ? "Aura" : "You"): \(message.text.value)")
    }
}
