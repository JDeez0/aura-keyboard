//
//  OnboardingAndBridgeTests.swift
//  AuraHostTests
//
//  Age gate, keyboard config derivation, keyboard status inference, and the copy
//  guarantees that make the Full Access screen the thing R5 needs it to be.
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class AgeGateTests: XCTestCase {

    private let calendar = FixedClock.utcCalendar

    private func birthday(yearsAgo: Double) -> Date {
        Fixture.now.addingTimeInterval(-yearsAgo * 365.25 * 86_400)
    }

    func testExactlyEighteenPasses() {
        let eighteenthBirthday = calendar.date(byAdding: .year, value: -18, to: Fixture.now)!
        XCTAssertTrue(AgeGate.isAdult(dateOfBirth: eighteenthBirthday, now: Fixture.now, calendar: calendar))
    }

    func testTheDayBeforeTheEighteenthBirthdayFails() {
        let almost = calendar.date(byAdding: .day, value: 1, to:
            calendar.date(byAdding: .year, value: -18, to: Fixture.now)!)!
        XCTAssertFalse(AgeGate.isAdult(dateOfBirth: almost, now: Fixture.now, calendar: calendar))
    }

    func testClearlyUnderAgeFails() {
        XCTAssertFalse(AgeGate.isAdult(dateOfBirth: birthday(yearsAgo: 14), now: Fixture.now, calendar: calendar))
    }

    func testClearlyOverAgePasses() {
        XCTAssertTrue(AgeGate.isAdult(dateOfBirth: birthday(yearsAgo: 40), now: Fixture.now, calendar: calendar))
    }

    func testAFutureBirthDateFails() {
        XCTAssertFalse(AgeGate.isAdult(
            dateOfBirth: Fixture.now.addingTimeInterval(86_400),
            now: Fixture.now,
            calendar: calendar
        ))
    }

    func testTheThresholdIsEighteenPerScope() {
        XCTAssertEqual(AgeGate.minimumAge, 18, "planning/00-v1-scope.md locks v1 to 18+")
    }
}

final class KeyboardConfigTests: XCTestCase {

    func testConfigTakesTheLowestBarAcrossEnabledRules() {
        let rules = [
            Fixture.rule(trigger: Fixture.trigger(sensitivity: .gentle, minimumLength: 200)),
            Fixture.rule(trigger: Fixture.trigger(sensitivity: .strict, minimumLength: 40)),
            Fixture.rule(enabled: false, trigger: Fixture.trigger(threshold: 0.01, minimumLength: 1))
        ]

        let config = KeyboardConfig.derive(from: rules)

        XCTAssertTrue(config.isContentAnalysisEnabled)
        XCTAssertEqual(config.lowestThreshold, Sensitivity.strict.threshold, accuracy: 0.0001)
        XCTAssertEqual(config.minimumMessageLength, 40)
    }

    /// The user's "how quickly" preference reaches the keyboard.
    ///
    /// It was a constant inside the keyboard, chosen by nobody. If this stops
    /// crossing the boundary the setting still moves in the UI and changes
    /// nothing at all, which is the worst kind of broken.
    func testNudgeSpeedReachesTheKeyboard() {
        let rule = Fixture.rule()
        XCTAssertEqual(KeyboardConfig.derive(from: [rule], nudgeSpeed: .afterAMoment).sustainedSamplesRequired, 2)
        XCTAssertEqual(KeyboardConfig.derive(from: [rule], nudgeSpeed: .promptly).sustainedSamplesRequired, 1)
        // Also on the switched-off path, or turning every rule off would
        // silently restore the default the moment one came back.
        XCTAssertEqual(KeyboardConfig.derive(from: [], nudgeSpeed: .promptly).sustainedSamplesRequired, 1)
    }

    /// A CONFIG OR DOCUMENT SAVED BEFORE THIS FIELD EXISTED MUST STILL DECODE.
    ///
    /// Synthesised Codable requires every key, so adding one would make every
    /// config already in the App Group — and every document already on a phone —
    /// fail to decode. The keyboard would fall back to its defaults and quietly
    /// stop honouring the user's settings, and the app would reset preferences,
    /// with nothing anywhere saying why.
    func testOlderSavedDataStillDecodes() throws {
        let oldConfig = Data("""
        {"version":1,"isContentAnalysisEnabled":true,"lowestThreshold":0.78,"minimumMessageLength":60,"sampleInterval":3,"nudgePrompt":"Take a breath.","keywordCues":[]}
        """.utf8)
        let decoded = try JSONDecoder().decode(KeyboardConfig.self, from: oldConfig)
        XCTAssertEqual(decoded.sustainedSamplesRequired, 2, "missing key falls back to the default")
        XCTAssertEqual(decoded.minimumMessageLength, 60, "and everything else survives")

        let oldPrefs = Data(#"{"notificationsEnabled":true,"reflectionEngine":"scripted","aggregateStatsOptIn":false}"#.utf8)
        let prefs = try JSONDecoder().decode(Preferences.self, from: oldPrefs)
        XCTAssertEqual(prefs.nudgeSpeed, .afterAMoment)
        XCTAssertTrue(prefs.notificationsEnabled)
    }

    /// A RULE THE INTERVIEW BUILT IMPOSES NO LENGTH FLOOR.
    ///
    /// Founder, of his own rule about being told to kill yourself: "i said
    /// nothing abouut length. but when I type 'kill yourself' the flagger doesnt
    /// flag". It could not — `Rule.starter`'s trigger carries a 60-character
    /// minimum, the interview never mentions it, and at 13 characters the sample
    /// was discarded before the classifier ever saw it.
    ///
    /// An interview rule keeps its length spec in `watchConfig`, where the
    /// person put it if they wanted one. Only a rule hand-made in the editor,
    /// where the field is visible, still brings a floor.
    func testAnInterviewRuleContributesNoLengthFloor() {
        var interviewRule = Fixture.rule(trigger: Fixture.trigger(minimumLength: 60))
        interviewRule.watchConfig = RuleConfig(
            describedAs: "angry messages, telling someone to kill themself",
            watches: [Watch(signal: .hostility, scale: .absolute, threshold: 0.8)],
            combine: .all,
            budget: .monthly)

        XCTAssertEqual(KeyboardConfig.derive(from: [interviewRule]).minimumMessageLength, 0,
                       "a floor the author never set must not silence their rule")

        // The editor's own rules are untouched: that field is visible there.
        let editorRule = Fixture.rule(trigger: Fixture.trigger(minimumLength: 60))
        XCTAssertEqual(KeyboardConfig.derive(from: [editorRule]).minimumMessageLength, 60)

        // Mixed: the interview rule's zero wins, which is the point — the
        // keyboard scores the short message and each rule still judges it.
        XCTAssertEqual(KeyboardConfig.derive(from: [interviewRule, editorRule]).minimumMessageLength, 0)
    }

    /// With nothing enabled the keyboard is told to stop analysing entirely — which means
    /// it stops reading text at all. Least privilege, driven by the user's own settings.
    func testNoEnabledRulesTurnsContentAnalysisOff() {
        let config = KeyboardConfig.derive(from: [Fixture.rule(enabled: false)])
        XCTAssertFalse(config.isContentAnalysisEnabled)
        XCTAssertEqual(config.lowestThreshold, 1.0)
    }

    func testNoRulesAtAllTurnsContentAnalysisOff() {
        XCTAssertFalse(KeyboardConfig.derive(from: []).isContentAnalysisEnabled)
    }

    func testKeywordCuesAreForwardedFromEveryEnabledRule() {
        var withCues = Fixture.rule()
        withCues.trigger.keywordCues = [UserAuthoredText(literal: "whatever"), UserAuthoredText(literal: "fine")]
        var disabled = Fixture.rule(enabled: false)
        disabled.trigger.keywordCues = [UserAuthoredText(literal: "ignored")]

        let config = KeyboardConfig.derive(from: [withCues, disabled])

        XCTAssertEqual(config.keywordCues.map(\.value), ["whatever", "fine"])
    }

    func testTheNudgePromptIsTheUsersOwnText() {
        let prompt = UserAuthoredText(literal: "Put the phone down, love.")
        let config = KeyboardConfig.derive(from: [Fixture.rule()], prompt: prompt)
        XCTAssertEqual(config.nudgePrompt, prompt)
    }

    func testConfigRoundTrips() throws {
        let config = KeyboardConfig.derive(from: [Fixture.rule()])
        let data = try AuraCoders.documentEncoder.encode(config)
        XCTAssertEqual(try AuraCoders.documentDecoder.decode(KeyboardConfig.self, from: data), config)
    }

    func testSampleIntervalHasAFloor() {
        let config = KeyboardConfig(
            isContentAnalysisEnabled: true,
            lowestThreshold: 0.5,
            minimumMessageLength: 10,
            sampleInterval: 0.01,
            nudgePrompt: KeyboardConfig.defaultPrompt
        )
        XCTAssertGreaterThanOrEqual(config.sampleInterval, 0.5, "a runaway sample rate would drain the battery")
    }
}

final class KeyboardStatusTests: XCTestCase {

    func testASignalInTheBufferProvesTheKeyboardRanWithFullAccess() {
        // Writing to the shared container requires `RequestsOpenAccess` plus the user
        // granting Full Access, so a signal existing is itself the evidence.
        let signals = InMemorySignalStore(signals: [Fixture.signal(at: Fixture.now.addingTimeInterval(-60))])
        let bridge = KeyboardBridge(defaults: nil, files: InMemoryFileStore(), signals: signals)

        guard case .activeWithFullAccess(let lastSeen) = bridge.status(now: Fixture.now) else {
            return XCTFail("expected activeWithFullAccess")
        }
        XCTAssertEqual(lastSeen, Fixture.now.addingTimeInterval(-60))
    }

    /// "Unknown" is not "not installed". The UI must never accuse the user of not having
    /// done something they may well have done.
    func testNoEvidenceReportsUnknownRatherThanNotInstalled() {
        let bridge = KeyboardBridge(defaults: nil, files: InMemoryFileStore(), signals: InMemorySignalStore())
        let status = bridge.status(now: Fixture.now)
        XCTAssertFalse(status.isConfirmedActive)
        // Either `.unknown` or `.installedNotYetUsed` depending on the host's own
        // `AppleKeyboards` default; neither is a claim that the keyboard is absent.
        if case .activeWithFullAccess = status { XCTFail("no evidence should not imply full access") }
        if case .activeWithoutFullAccess = status { XCTFail("no evidence should not imply the keyboard ran") }
    }

    func testConfigWritesGoThroughTheFileStore() throws {
        let files = InMemoryFileStore()
        let bridge = KeyboardBridge(defaults: nil, files: files, signals: InMemorySignalStore())

        try bridge.writeConfig(KeyboardConfig.derive(from: [Fixture.rule()]))

        XCTAssertTrue(files.exists(.keyboardConfig))
    }

    /// The config file is read by the keyboard extension, which runs while the device may
    /// be locked. A `.complete` protection class would make it unreadable then.
    func testExtensionReadableFilesAvoidTheStrictestProtectionClass() {
        for file in [StoreFile.sharedState, StoreFile.keyboardConfig] {
            XCTAssertTrue(
                file.writingOptions.contains(.completeFileProtectionUntilFirstUserAuthentication),
                "\(file.rawValue) is read by an extension and must survive a locked device"
            )
            XCTAssertFalse(file.writingOptions.contains(.completeFileProtection))
        }
    }

    func testHostPrivateFilesUseAStricterProtectionClass() {
        XCTAssertTrue(StoreFile.document.writingOptions.contains(.completeFileProtectionUnlessOpen))
    }

    func testEveryStoreFileIsWrittenAtomically() {
        for file in StoreFile.allCases {
            XCTAssertTrue(file.writingOptions.contains(.atomic), "\(file.rawValue) must not tear on crash")
        }
    }
}

final class OnboardingCopyTests: XCTestCase {

    /// R5 is the biggest funnel risk in the product. The Full Access screen's ordering is
    /// the mitigation, so it is pinned here rather than left to whoever edits the copy next.
    func testFullAccessCopyNamesApplesWarningBeforeReassuring() {
        XCTAssertTrue(OnboardingCopy.fullAccessAppleWarning.contains("credit card"),
                      "quote the warning the user is about to see, before they see it")
        XCTAssertTrue(OnboardingCopy.fullAccessConcession.contains("accurate"),
                      "concede that the warning is true — denying it is both false and detectable")
    }

    func testFullAccessCopyMakesAStructuralClaimNotAPromise() {
        let text = OnboardingCopy.fullAccessStructure
        XCTAssertTrue(text.contains("no field for text"))
        XCTAssertTrue(text.contains("reject"))
        XCTAssertFalse(text.lowercased().contains("we promise"))
        XCTAssertFalse(text.lowercased().contains("trust us"))
    }

    func testFullAccessCopyOffersARealWayOut() {
        XCTAssertTrue(OnboardingCopy.fullAccessChoice.contains("don't have to"))
        XCTAssertFalse(OnboardingCopy.fullAccessSkip.isEmpty)
        XCTAssertFalse(OnboardingCopy.fullAccessSkip.lowercased().contains("miss out"),
                       "the decline option must not be shame-framed")
    }

    func testAgeGateCopyPromisesNotToKeepTheBirthday() {
        XCTAssertTrue(OnboardingCopy.ageGateFootnote.contains("never saved"))
    }

    /// The privacy inventory drives the App Store privacy label and the in-app page, so
    /// it must state both halves — what is kept and what is not.
    func testPrivacyInventoryCoversBothKeptAndNotKept() {
        XCTAssertFalse(OnboardingCopy.privacyInventory.filter(\.kept).isEmpty)
        XCTAssertFalse(OnboardingCopy.privacyInventory.filter { !$0.kept }.isEmpty)
        XCTAssertTrue(OnboardingCopy.privacyInventory.contains {
            !$0.kept && $0.item.lowercased().contains("type in other apps")
        })
    }

    /// The one deliberate exception, and why it is not a hole in the check.
    ///
    /// `MLXReflectionEngine.OutputValidator.forbidden` is documented in
    /// `docs/claims-language.md` §5.3 as the seed denylist for **G2 — the model output
    /// filter**. Substring matching is the right instrument there precisely because no
    /// human reviews generated text: `"diagnos"` has to catch diagnose / diagnosis /
    /// diagnostic in one rule, and a false positive costs one regenerated sentence.
    ///
    /// Applied to *hand-authored shipped copy* the same substring collides with the app's
    /// own settings screen, which is called Diagnostics (`Settings/DiagnosticsView.swift`,
    /// `.navigationTitle("Diagnostics")`, linked from `SettingsView` as
    /// `NavigationLink("Diagnostics")`). "Settings → Diagnostics" is a navigation
    /// instruction pointing at a real screen; it makes no claim about anyone's mental
    /// state, and rewording it would leave onboarding telling the user to open a screen
    /// that does not exist under that name.
    ///
    /// So exactly one literal is excused, it is the app's own screen label, and it is
    /// removed from the text rather than the term being removed from the list — every
    /// other occurrence of `"diagnos"` anywhere in onboarding copy still fails this test.
    private static let permittedNavigationLabels = ["settings → diagnostics"]

    func testNoOnboardingCopyUsesRedListLanguage() {
        let strings = [
            OnboardingCopy.welcomeBody,
            OnboardingCopy.ageGateBody,
            OnboardingCopy.privacyBody,
            OnboardingCopy.installBody,
            OnboardingCopy.fullAccessAppleWarning,
            OnboardingCopy.fullAccessConcession,
            OnboardingCopy.fullAccessStructure,
            OnboardingCopy.fullAccessChoice,
            OnboardingCopy.screenTimeBody,
            OnboardingCopy.screenTimeUnavailableBody,
            OnboardingCopy.firstRuleBody,
            OnboardingCopy.doneBody
        ] + OnboardingCopy.privacyInventory.map(\.detail)

        for text in strings {
            var lowered = text.lowercased()
            for label in Self.permittedNavigationLabels {
                lowered = lowered.replacingOccurrences(of: label, with: "settings")
            }
            for forbidden in MLXReflectionEngine.OutputValidator.forbidden {
                XCTAssertFalse(lowered.contains(forbidden),
                               "onboarding copy contains red-list term “\(forbidden)”")
            }
        }
    }

    /// Guards the carve-out above: if the Diagnostics screen is ever renamed, this fails
    /// and the exception has to be revisited rather than silently excusing a term that no
    /// longer names anything.
    func testThePermittedNavigationLabelStillNamesARealScreen() {
        XCTAssertTrue(
            OnboardingCopy.fullAccessStructure.lowercased().contains("settings → diagnostics"),
            "the only excused red-list occurrence is gone — delete the carve-out"
        )
    }

    func testOnboardingStepsAreInTheOrderTheScopeDocSpecifies() {
        XCTAssertEqual(
            OnboardingStep.allCases,
            [.welcome, .ageGate, .privacy, .installKeyboard, .fullAccess, .screenTime, .firstRule, .done]
        )
    }
}

final class ShieldAvailabilityTests: XCTestCase {

    func testOnlyAuthorizationProblemsAreWorthAskingAgainAbout() {
        XCTAssertTrue(ShieldUnavailableReason.authorizationNotDetermined.isRecoverableByUser)
        XCTAssertTrue(ShieldUnavailableReason.authorizationDenied.isRecoverableByUser)
        XCTAssertFalse(ShieldUnavailableReason.entitlementUnavailable.isRecoverableByUser)
        XCTAssertFalse(ShieldUnavailableReason.frameworkUnavailable.isRecoverableByUser)
        XCTAssertFalse(ShieldUnavailableReason.restricted.isRecoverableByUser)
        XCTAssertFalse(ShieldUnavailableReason.simulatorUnsupported.isRecoverableByUser)
    }

    /// Aura ships without Screen Time. Every unavailable reason must therefore explain
    /// what still works, not just what does not.
    func testEveryUnavailableReasonExplainsWhatStillWorks() {
        let reasons: [ShieldUnavailableReason] = [
            .frameworkUnavailable, .entitlementUnavailable, .authorizationNotDetermined,
            .authorizationDenied, .restricted, .simulatorUnsupported
        ]
        for reason in reasons {
            XCTAssertFalse(reason.userFacingText.isEmpty)
        }
        for reason in [ShieldUnavailableReason.frameworkUnavailable, .entitlementUnavailable,
                       .authorizationDenied, .restricted] {
            let text = reason.userFacingText.lowercased()
            XCTAssertTrue(
                text.contains("nudge") || text.contains("remind"),
                "\(reason.rawValue) should say what Aura still does: \(reason.userFacingText)"
            )
        }
    }

    func testTheDegradedControllerIsAWorkingImplementationNotACrash() async {
        let controller = NudgeOnlyShieldController(reason: .entitlementUnavailable)

        XCTAssertEqual(controller.availability, .unavailable(.entitlementUnavailable))
        // Hoisted out of the assertion: XCTAssert's arguments are autoclosures and
        // cannot contain `await`.
        let outcome = await controller.requestAuthorization()
        XCTAssertEqual(outcome, .denied(.entitlementUnavailable))

        let plan = LockoutPlan(
            ruleID: RuleID(),
            ruleNameSnapshot: UserAuthoredText(literal: "r"),
            selection: Fixture.selection(),
            duration: LockoutDuration(minutes: 5),
            shieldMessage: UserAuthoredText(literal: "m"),
            startedAt: Fixture.now,
            reflectionEntryID: UUID()
        )
        guard case .failure(let failure) = await controller.begin(plan) else {
            return XCTFail("the degraded controller must report failure, not pretend to succeed")
        }
        XCTAssertEqual(failure, .unavailable(.entitlementUnavailable))

        // And the escape hatch must never throw or hang, even here.
        await controller.endAll(at: Fixture.now)
        XCTAssertTrue(controller.activeLockouts.isEmpty)
    }

    func testTheConcurrentLockoutPoolIsBelowApplesLimits() {
        // 50 named ManagedSettingsStores per process (WWDC22 110336), and an
        // undocumented ~20-activity DeviceActivity limit that each lockout consumes.
        XCTAssertLessThanOrEqual(AppGroup.StoreName.poolSize, 20)
        XCTAssertLessThanOrEqual(AppGroup.StoreName.poolSize, 50)
        XCTAssertEqual(AppGroup.StoreName.all.count, AppGroup.ActivityName.all.count)
    }
}
