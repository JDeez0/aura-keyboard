//
//  OnboardingView.swift
//  AuraHost — Onboarding
//
//  Seven steps: welcome → age gate → privacy → install keyboard → Full Access →
//  Screen Time → first rule. Copy lives in `OnboardingCopy.swift`.
//
//  Deferred to Phase 4 (`planning/03-build-plan-v2-realistic.md`, Decision 3): the 3D
//  line-platform and "orb of lightning" treatment described in
//  `docs/onboarding-screen-visual-design.md`. That doc specifies SceneKit/Metal work
//  that the v2 plan explicitly moved out of Phase 1. The step *structure* here matches
//  the conversational flow that design implies — one question per screen, progressive,
//  with free-text and multiple-choice inputs — so the visual layer can be dropped on top
//  without reworking the flow.
//

import SwiftUI
import UIKit

struct OnboardingView: View {

    @EnvironmentObject private var model: AppModel
    @State private var step: OnboardingStep = .welcome

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ProgressView(value: Double(step.order), total: Double(OnboardingStep.done.order))
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .accessibilityLabel("Step \(step.order + 1) of \(OnboardingStep.allCases.count)")

                ScrollView {
                    Group {
                        switch step {
                        case .welcome:         WelcomeStep(advance: advance)
                        case .ageGate:         AgeGateStep(advance: advance)
                        case .privacy:         PrivacyStep(advance: advance)
                        case .installKeyboard: InstallKeyboardStep(advance: advance)
                        case .fullAccess:      FullAccessStep(advance: advance)
                        case .screenTime:      ScreenTimeStep(advance: advance)
                        case .firstRule:       FirstRuleStep(advance: advance)
                        case .done:            DoneStep()
                        }
                    }
                    .padding()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        // Resume where the user left off. Done reactively, not just once in
        // `.onAppear`: on a cold relaunch (iOS reclaims the app during a trip to
        // Settings) the document loads asynchronously, so `.onAppear` often runs
        // while `model.document` is still `.empty` — reading `.welcome` and
        // stranding the user at the start. Re-checking whenever the persisted
        // furthest step changes catches the late load. Forward-only, so it never
        // undoes progress the user made this session.
        .onAppear { resumeToFurthestStep() }
        .onChange(of: model.document.onboarding.furthestStep) { _, _ in resumeToFurthestStep() }
        // Persist the displayed step immediately, so leaving for Settings and
        // being killed still resumes exactly here.
        .onChange(of: step) { _, newValue in model.reachStep(newValue) }
    }

    private func resumeToFurthestStep() {
        let saved = model.document.onboarding.furthestStep
        if saved.order > step.order {
            withAnimation { step = saved }
        }
    }

    private func advance() {
        model.markOnboardingStep(step)
        let next = OnboardingStep.allCases[min(step.order + 1, OnboardingStep.allCases.count - 1)]
        withAnimation { step = next }
        if next == .done { model.markOnboardingStep(.done) }
    }
}

// MARK: - Shared chrome

private struct StepScaffold<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(title)
                .font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NumberedSteps: View {
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, text in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1)")
                        .font(.caption.weight(.bold))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.secondary.opacity(0.15)))
                    Text(text)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private func openSystemSettings() {
    // `UIApplication.openSettingsURLString` opens *Aura's own* page in Settings. There is
    // no public URL that deep-links to Keyboards or to Full Access — the `App-prefs:`
    // schemes that appear in blog posts are private and get apps rejected. So the copy
    // gives the taps rather than promising a jump.
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    UIApplication.shared.open(url)
}

// MARK: - Steps

private struct WelcomeStep: View {
    let advance: () -> Void

    var body: some View {
        StepScaffold(title: OnboardingCopy.welcomeTitle, subtitle: OnboardingCopy.welcomeBody) {
            Button(OnboardingCopy.welcomeAction, action: advance)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
    }
}

private struct AgeGateStep: View {

    @EnvironmentObject private var model: AppModel
    let advance: () -> Void

    @State private var dateOfBirth = Calendar.current.date(byAdding: .year, value: -30, to: Date()) ?? Date()
    @State private var showFailure = false

    var body: some View {
        StepScaffold(title: OnboardingCopy.ageGateTitle, subtitle: OnboardingCopy.ageGateBody) {
            DatePicker(
                OnboardingCopy.ageGateFieldLabel,
                selection: $dateOfBirth,
                in: ...Date(),
                displayedComponents: .date
            )
            .datePickerStyle(.compact)

            Text(OnboardingCopy.ageGateFootnote)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if showFailure {
                Text(OnboardingCopy.ageGateFailure)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            Button(OnboardingCopy.ageGateAction) {
                if AgeGate.isAdult(dateOfBirth: dateOfBirth, now: Date()) {
                    // Only the confirmation instant is recorded. `dateOfBirth` stays in
                    // this view's `@State` and dies with the view.
                    model.confirmAdult()
                    advance()
                } else {
                    showFailure = true
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}

// `enum AgeGate` now lives in `Core/Models/AgeGate.swift`. It is pure date arithmetic
// with legal consequences; trapping it in a SwiftUI file kept it out of every build that
// could actually test it.

private struct PrivacyStep: View {
    let advance: () -> Void

    var body: some View {
        StepScaffold(title: OnboardingCopy.privacyTitle, subtitle: OnboardingCopy.privacyBody) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(OnboardingCopy.privacyInventory) { row in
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
                    .accessibilityLabel("\(row.kept ? "Kept" : "Never kept"): \(row.item). \(row.detail)")
                }
            }

            Button(OnboardingCopy.privacyAction, action: advance)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
    }
}

private struct InstallKeyboardStep: View {

    @EnvironmentObject private var model: AppModel
    let advance: () -> Void

    var body: some View {
        StepScaffold(title: OnboardingCopy.installTitle, subtitle: OnboardingCopy.installBody) {
            NumberedSteps(steps: OnboardingCopy.installSteps)

            Text(OnboardingCopy.installFootnote)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if model.keyboardStatus.isConfirmedActive {
                Label("Aura keyboard detected", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            }

            VStack(spacing: 12) {
                Button(OnboardingCopy.installAction, action: openSystemSettings)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                Button(OnboardingCopy.installSkip, action: advance)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// The R5 screen. Ordering is the whole design: Apple's warning first, the concession
/// second, the structural guarantee third, the way out fourth.
private struct FullAccessStep: View {

    let advance: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(OnboardingCopy.fullAccessTitle)
                .font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            // 1. Name the fear before iOS does.
            Text(OnboardingCopy.fullAccessAppleWarning)
                .font(.body.weight(.medium))
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.secondary.opacity(0.12))
                )

            // 2. Concede what is true.
            Text(OnboardingCopy.fullAccessConcession)
                .foregroundStyle(.secondary)

            // 3. Structural claim, not a promise.
            Text(OnboardingCopy.fullAccessStructure)

            // 4. A real way out.
            Text(OnboardingCopy.fullAccessChoice)
                .foregroundStyle(.secondary)

            NumberedSteps(steps: OnboardingCopy.fullAccessSteps)

            VStack(spacing: 12) {
                Button(OnboardingCopy.fullAccessAction, action: openSystemSettings)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                // The affirmative continue for someone who has already enabled
                // Full Access (matching the Install-Keyboard step's "I've done
                // this"). Distinct from the decline below, so a user who granted
                // it can move forward without re-opening Settings and without
                // being framed as opting out of the feature.
                Button(OnboardingCopy.fullAccessDone, action: advance)
                    .controlSize(.large)
                // Not greyed out, not small, not last-resort styled.
                Button(OnboardingCopy.fullAccessSkip, action: advance)
                    .controlSize(.large)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ScreenTimeStep: View {

    @EnvironmentObject private var model: AppModel
    let advance: () -> Void
    @State private var isRequesting = false
    @State private var outcomeText: String?

    var body: some View {
        StepScaffold(
            title: OnboardingCopy.screenTimeTitle,
            subtitle: canRequest ? OnboardingCopy.screenTimeBody : OnboardingCopy.screenTimeUnavailableBody
        ) {
            if let outcomeText {
                Text(outcomeText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 12) {
                if canRequest {
                    Button {
                        Task {
                            isRequesting = true
                            let outcome = await model.requestScreenTimeAuthorization()
                            isRequesting = false
                            switch outcome {
                            case .granted:
                                advance()
                            case .cancelled:
                                outcomeText = "No problem — you can turn this on later in Settings."
                            case .denied(let reason):
                                outcomeText = reason.userFacingText
                            }
                        }
                    } label: {
                        if isRequesting {
                            ProgressView()
                        } else {
                            Text(OnboardingCopy.screenTimeAction)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isRequesting)
                }

                Button(OnboardingCopy.screenTimeSkip, action: advance)
                    .controlSize(.large)
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// Do not offer a button that cannot work. When the entitlement is missing the
    /// screen explains the situation instead of producing a system error.
    private var canRequest: Bool {
        switch model.shieldAvailability {
        case .available: return true
        case .unavailable(let reason): return reason.isRecoverableByUser
        }
    }
}

private struct FirstRuleStep: View {

    @EnvironmentObject private var model: AppModel
    let advance: () -> Void
    @State private var showingInterview = false

    var body: some View {
        StepScaffold(title: OnboardingCopy.firstRuleTitle, subtitle: OnboardingCopy.firstRuleBody) {
            if let first = model.document.rules.first {
                RuleSummaryCard(rule: first)
            }

            VStack(spacing: 12) {
                Button(OnboardingCopy.firstRuleAction) { showingInterview = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                if model.document.rules.isEmpty {
                    Button(OnboardingCopy.firstRuleSkip, action: advance)
                        .controlSize(.large)
                    // Skipping is allowed, but it is NOT allowed to be silent.
                    // A skipped setup used to leave Aura watching for nothing
                    // with no indication anywhere, which is how the product
                    // shipped with its headline feature switched off.
                    Text(OnboardingCopy.firstRuleSkipConsequence)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else {
                    Button("Done", action: advance).controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showingInterview) {
            NavigationStack {
                InterviewView { config in
                    model.saveInterviewResult(config)
                    showingInterview = false
                }
            }
        }
    }
}

private struct DoneStep: View {

    @EnvironmentObject private var model: AppModel

    var body: some View {
        StepScaffold(title: OnboardingCopy.doneTitle, subtitle: OnboardingCopy.doneBody) {
            Button(OnboardingCopy.doneAction) {
                model.completeOnboarding()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}
