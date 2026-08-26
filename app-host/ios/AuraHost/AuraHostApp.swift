//
//  AuraHostApp.swift
//  AuraHost (target: com.jasperdeen.aura)
//
//  Entry point. Deliberately thin: build the dependency graph, hand it to `AppModel`,
//  and let `RootView` decide between onboarding and the tab bar.
//

import SwiftUI

@main
struct AuraHostApp: App {

    @StateObject private var model = AppModel(dependencies: .live())
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // KNOWN-12 host-side geometry capture (DEBUG-only no-op in Release).
        KeyboardFrameDiagnostic.shared.install()
        // gh#256: Foundation Models differential probe (diagnostic; remove
        // with the spike). Logs only; never blocks launch.
        FoundationModelsProbe.run()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .task { await model.start() }
                .onChange(of: scenePhase) { _, phase in
                    // Foreground is the only reliable moment Aura gets. Everything that
                    // needs re-checking — Screen Time authorization the user may have
                    // revoked in iOS Settings, expired lockouts a DeviceActivity callback
                    // may have missed, signals the keyboard wrote while the app was
                    // dead — happens here.
                    guard phase == .active else { return }
                    Task { await model.refresh() }
                }
        }
    }
}
