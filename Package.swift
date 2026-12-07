// swift-tools-version: 6.0
//
//  Package.swift — Linux build of Aura's *pure* Swift.
//
//  This manifest exists for ONE reason: to put a compiler in front of the parts of the
//  Swift codebase that do not need Apple frameworks, so they stop being unverified prose.
//  It is NOT the shipping build. The app is built from Xcode projects on macOS; this
//  package references the existing files in place via `path:` + `sources:` and moves
//  nothing.
//
//  What is deliberately absent: every file that imports UIKit, SwiftUI, FamilyControls,
//  ManagedSettings, ManagedSettingsUI, DeviceActivity or UserNotifications. Those cannot
//  compile on Linux and are listed, file by file, in `docs/swift-on-linux.md`.
//
//  Target names are `AuraKeyboard` and `AuraHost` — not `*Core` — because the existing
//  test files already say `@testable import AuraKeyboard` / `@testable import AuraHost`
//  and renaming the modules would mean editing 18 test files for no gain.
//
//  Run: scripts/swift_build.sh, scripts/swift_test.sh
//

import PackageDescription

let package = Package(
    name: "Aura",
    // Without this, SwiftPM defaults to a pre-10.15 macOS deployment target, and every
    // `async`/`await` declaration in Core/Reflection and Core/Safety fails to compile
    // with "concurrency is only available in macOS 10.15.0 or newer" — a real macOS
    // toolchain hits this immediately; it was invisible from Linux, where availability
    // isn't gated by an Apple OS version at all. .v13 covers concurrency with margin and
    // matches Sonoma, the oldest macOS this was ever actually built and run on.
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AuraSignalKit", targets: ["AuraSignalKit"]),
        .library(name: "AuraSafetyKit", targets: ["AuraSafetyKit"]),
        .library(name: "AuraClassifierKit", targets: ["AuraClassifierKit"]),
        .library(name: "AuraKeyboard", targets: ["AuraKeyboard"]),
        .library(name: "AuraHost", targets: ["AuraHost"]),
    ],
    targets: [

        // MARK: - Shared wire format
        //
        // The one declaration of what crosses the keyboard→host process boundary.
        // Pure Foundation, so all of it builds here.
        .target(
            name: "AuraSignalKit",
            path: "Shared/AuraSignalKit",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),

        // MARK: - Shared safety interlock
        //
        // `CrisisLexicon` / `CrisisTextNormalizer`. Deliberately NOT folded into
        // AuraSignalKit: that module declares the App Group wire format and nothing else,
        // and the crisis lexicon crosses no boundary — it is a rule each process applies
        // independently. Both targets link it because there must be exactly one list.
        .target(
            name: "AuraSafetyKit",
            path: "Shared/AuraSafetyKit",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),

        // MARK: - The escalation classifier
        //
        // Its own module for the same reason AuraSafetyKit is: two processes need
        // the identical thing and there must be exactly one of it. The keyboard
        // scores what is being typed; the HOST scores the example messages a user
        // pastes during setup, so their own bar can be measured rather than
        // guessed. Pure Foundation — no UIKit, no keyboard types.
        .target(
            name: "AuraClassifierKit",
            path: "Shared/AuraClassifierKit",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),

        // MARK: - Keyboard extension, pure-logic subset
        //
        // Every file below is UIKit-free by its own file header, verified against
        // the source rather than taken on faith — this is the one place that
        // claim is actually enforced, since a stray `import UIKit` here fails the
        // Linux build immediately instead of silently going unbuilt.
        // `AuraClassifier.swift` is included too because its Apple-only bits
        // already sit behind `#if canImport(os)`.
        .target(
            name: "AuraKeyboard",
            dependencies: ["AuraSignalKit", "AuraSafetyKit", "AuraClassifierKit"],
            path: "app-host/keyboards/ios",
            exclude: [
                "README.md",
                "lexicon-en.txt",
                "lexicon-blocklist.txt",
                "unigram-en.txt",
                "bigram-en.txt",
                "nb_v0.json",
                "KeyboardTests",
                "Tests",
                // iOS-26 SDK only (FoundationModels); built by Xcode on macOS.
                "FoundationModelsSpike.swift",
                // UIKit. Cannot compile on Linux; built by Xcode on macOS.
                "AuraKeyboardController.swift",
                "KaomojiPanelView.swift",
                "KeyFeedback.swift",
                "KeyView.swift",
                "KeyboardTheme.swift",
                "KeyboardView.swift",
                "ReflectCard.swift",
                "SuggestionBarView.swift",
            ],
            sources: [
                "AlwaysCapitalized.swift",
                "Autocorrect.swift",
                "CaretStep.swift",
                "ContextLanguageModel.swift",
                "FullAccessGate.swift",
                "KeyboardChromePolicy.swift",
                "LanguageModelLoader.swift",
                // Store logic is pure; file I/O is `#if canImport(Darwin)`.
                "LearnedWords.swift",
                // The accepted-corrections store: pure logic + a Darwin-only
                // file loader, same split as LearnedWords.swift.
                "AcceptedCorrections.swift",
                // The App-Group container lookup is behind `#if canImport(Darwin)`, the
                // same guard `Core/Persistence/FileStore.swift` uses. The decode and
                // policy logic — which is all the tests touch — is pure Foundation.
                "KeyboardBandHeight.swift",
                "MemoryFootprint.swift",
                "KeyboardConfig.swift",
                "KaomojiCatalog.swift",
                "KeyboardLayout.swift",
                "KeyboardMode.swift",
                "NextWordPredictor.swift",
                "ProperNouns.swift",
                "RetroCorrector.swift",
                "SignalEmitter.swift",
                "ConfusionSetCorrector.swift",
                "ContextSlipCorrector.swift",
                "SpaceCursorDrag.swift",
                "SplitWordCorrector.swift",
                "WordSegmenter.swift",
                "SuggestionComposer.swift",
                "SpatialWordScorer.swift",
                "TapAwareCorrector.swift",
                // Pure Foundation. `CrisisLexicon` now lives in Shared/AuraSafetyKit,
                // which this target links, so gate S1 resolves.
                "SuppressionGates.swift",
                "TapTrace.swift",
                "TextRingBuffer.swift",
                "TouchDecoder.swift",
                "WordCorrectionDecider.swift",
                // EscalationJudge + NudgeFeedbackBias — the redesign of the flagging
                // pipeline. Pure Foundation; replaces the old gate chain.
                "EscalationJudge.swift",
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),

        // MARK: - Host app, Core/ only
        //
        // Core/ is the protocol layer + models + the shipping implementations that do
        // not touch Screen Time. `Onboarding/OnboardingCopy.swift` and `Support/`
        // are Foundation-only and are covered by AuraHostTests, so they come along.
        .target(
            name: "AuraHost",
            dependencies: ["AuraSignalKit", "AuraSafetyKit", "AuraClassifierKit"],
            path: "app-host/ios/AuraHost",
            // Everything below imports SwiftUI, UIKit, FamilyControls, ManagedSettings,
            // DeviceActivity or UserNotifications. See docs/swift-on-linux.md.
            exclude: [
                // The app icon. Xcode compiles asset catalogs; SwiftPM would
                // report it as an unhandled resource and there is nothing on
                // Linux that wants it.
                "Assets.xcassets",
                "AuraHostApp.swift",
                "Insights/InsightsView.swift",
                "Onboarding/OnboardingView.swift",
                "Reflection/ReflectionDetailView.swift",
                "Reflection/ReflectionListView.swift",
                "Rules/AppSelectionField.swift",
                "Rules/RuleEditorView.swift",
                "Rules/RuleListView.swift",
                "Settings/DiagnosticsView.swift",
                "Settings/PrivacyInventoryView.swift",
                "Settings/SafetyCheckView.swift",
                "Settings/SettingsView.swift",
                "Shield/FamilyActivitySelectionBridge.swift",
                "Shield/FamilyControlsShieldController.swift",
                "Support/AppModel.swift",
                "Support/RootView.swift",
                // Composition root. `AppDependencies.live()` names `ShieldControllerFactory`
                // (FamilyControls) and `UserNotificationScheduler` (UserNotifications),
                // both of which are compiled out here, so the file cannot build on Linux
                // even though `AppDependencies.inMemory()` is pure. See docs/swift-on-linux.md.
                "Support/AppDependencies.swift",
            ],
            sources: [
                "Core",
                "Onboarding/OnboardingCopy.swift",
                "Support/AuraClock.swift",
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),

        // MARK: - Tests

        .testTarget(
            name: "AuraKeyboardTests",
            dependencies: ["AuraKeyboard", "AuraSignalKit", "AuraSafetyKit", "AuraClassifierKit"],
            path: "app-host/keyboards/ios/KeyboardTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),

        .testTarget(
            name: "AuraClassifierTests",
            dependencies: ["AuraKeyboard", "AuraClassifierKit"],
            path: "app-host/keyboards/ios/Tests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),

        .testTarget(
            name: "AuraHostTests",
            dependencies: ["AuraHost", "AuraSignalKit", "AuraSafetyKit", "AuraClassifierKit"],
            path: "app-host/ios/AuraHostTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
