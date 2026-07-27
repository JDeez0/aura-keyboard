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

/// G8 — EU AI Act Art. 50(1) disclosure: the user must be told they are talking to a
/// program, not a person, near the conversation itself — not only at onboarding and not
/// only in Settings/ToS. (GitHub #180.)
///
/// Sourcing: `docs/claims-language.md` §5.2 row G8 (the canonical sentence quoted there —
/// "You're talking to a program running on your phone, not a person." — is the basis for
/// both strings below); `docs/compliance/regulatory-landscape.md` §3.4, citing the
/// European Commission's Art. 50 implementation Guidelines, C(2026) 5054 final,
/// 20 July 2026:
///   * ¶38 — naming the underlying technology ("this uses an LLM") without explaining the
///     function is explicitly called out as insufficient, and disclosure only in
///     Settings/ToS does not satisfy Art. 50(5)'s first-interaction timing. Hence: plain
///     function, not a tech name, placed at the composer rather than only in Settings
///     (Settings already separately names the engine via `displayName`, e.g. "Aura
///     (built-in)" / "Aura (on-device model — ...)" — that is not this disclosure).
///   * ¶40 — "sustained and evolving interactions in sensitive or immersive contexts...
///     where users may express or experience emotional distress" need periodic,
///     context-aware reminders, not a single notice. Hence a persistent caption at the
///     composer AND a periodic in-thread reminder for longer conversations — either alone
///     would satisfy only part of ¶40.
///   * ¶45 — the "obvious" exception cannot be relied on for an audience that may include
///     vulnerable users. Aura's users are, by the product's own premise, sometimes in a
///     heightened emotional state, so this ships unconditionally — no "it's obviously a
///     bot" shortcut taken, and no way to dismiss it permanently.
///
/// Wording note: this applies identically to `ScriptedReflectionEngine` (what ships
/// today) and any future `MLXReflectionEngine` — Art. 50(1) does not distinguish
/// rule-based from generative systems, so the copy says "a program," never "an AI" or "a
/// model." Naming the technology is exactly what ¶38 calls insufficient on its own, and
/// "AI" alone would both overclaim what the scripted composer is (it is not a model at
/// all today) and underclaim what a future generative engine needs explained. This also
/// keeps the string outside `claims-language.md`'s red list by construction: it describes
/// what Aura *is* (a program, not a person) rather than asserting anything about the
/// user, so none of the three framing rules in §2 are even in play.
enum AIDisclosureCopy {

    /// Always visible directly above the composer — covers Art. 50(5)'s "first
    /// interaction" timing and every interaction after it, since it never goes away.
    /// Kept to one short line so it reads as a fact, not a warning banner.
    static let persistentCaption =
        "Aura is a program on this phone, replying automatically — not a person."

    /// Reappears periodically inside a long conversation (see
    /// `ReflectionDetailView.shouldShowDisclosureReminder`) for the "sustained...
    /// interactions" case ¶40 calls out by name. Fuller than the caption because it
    /// stands alone in the transcript rather than sitting next to the composer.
    static let periodicReminder =
        "Reminder: Aura is a program on this phone, not a person. It writes these " +
        "replies automatically from your rule and what you type here."
}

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

                        ForEach(Array(entry.transcript.enumerated()), id: \.element.id) { index, message in
                            MessageBubble(message: message)
                                .id(message.id)

                            // G8 periodic reminder — computed from position alone, never
                            // written into `entry.transcript`/`document`. It is
                            // presentation, not conversation content: it must never
                            // become something a future export, migration, or the model
                            // prompt itself has to carry. See `AIDisclosureCopy`.
                            if shouldShowDisclosureReminder(afterIndex: index, count: entry.transcript.count) {
                                disclosureReminder
                            }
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
            //
            // Deliberately NOT merged with the G8 AI disclosure (`AIDisclosureCopy`,
            // composer + periodic reminder below): this group answers "what data does
            // Aura have," an opt-in disclosure a curious user expands once. G8 answers
            // "who/what am I talking to," which Art. 50(5) requires to be given
            // proactively and to persist through the interaction — folding it in here
            // would make it exactly the collapsed-by-default, easy-to-never-open
            // disclosure the Commission's guidelines (¶38) say does not satisfy the
            // obligation. Same screen, adjacent questions, different disclosure duties.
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

    // MARK: G8 — AI disclosure

    /// Every `disclosureReminderPeriod` messages, except right at the end of the
    /// transcript — that position is already covered by the persistent caption sitting
    /// immediately below it, at the composer, and repeating it there too would read as
    /// nagging rather than informing.
    private func shouldShowDisclosureReminder(afterIndex index: Int, count: Int) -> Bool {
        let position = index + 1
        return position < count && position.isMultiple(of: Self.disclosureReminderPeriod)
    }

    private static let disclosureReminderPeriod = 6

    private var disclosureReminder: some View {
        HStack {
            Spacer(minLength: 24)
            Text(AIDisclosureCopy.periodicReminder)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer(minLength: 24)
        }
        .padding(.vertical, 4)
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
        VStack(alignment: .leading, spacing: 6) {
            // G8 persistent caption — always on screen whenever the composer is, which
            // is every screen of this conversation, not just the first. See
            // `AIDisclosureCopy`.
            Text(AIDisclosureCopy.persistentCaption)
                .font(.caption2)
                .foregroundStyle(.secondary)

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
