import DriveKit
import Observation
import OpticalCore
import SwiftUI

// MARK: - Window Manager

/// Owns the one `StateStore` and `DriveController` the whole app uses, and opens
/// the app's windows by id from anywhere (menus, App Intents, the guided tours). The
/// `openWindow` action comes from the first scene that appears (`SceneActionBinder`).
@Observable
@MainActor
final class WindowRouter {
    static let shared = WindowRouter()
    let store = StateStore()
    let driveController = DriveController()
    var openWindowAction: OpenWindowAction?
    var dismissWindowAction: DismissWindowAction?
    /// Set by View › Inspect Hybrid ISO/UDF LBA Layout; the main window shows the sector map in a sheet.
    var isHybridLBALayoutSheetShown = false

    func bindSceneActions(openWindow: OpenWindowAction, dismissWindow: DismissWindowAction) {
        self.openWindowAction = openWindow
        self.dismissWindowAction = dismissWindow
    }

    func openFloatingPhaseScopeWindow(driveID: String) {
        let targetID = driveController.driveForID(driveID)?.id ?? driveID
        guard !targetID.isEmpty else { return }
        driveController.setFloatingScopeOpen(for: targetID, isOpen: true)
        openWindowAction?(id: "phase-scope", value: targetID)
    }

    func closeFloatingPhaseScopeWindow(driveID: String, suckIntoMiniGraph: Bool = true) {
        driveController.setFloatingScopeOpen(for: driveID, isOpen: false, keepInlineVisible: suckIntoMiniGraph)
        dismissWindowAction?(id: "phase-scope", value: driveID)
    }

    func openMainWindow() { openWindowAction?(id: "main") }

    func openTrackMontageWindow() {
        SpliceWindowState.shared.isFloatingWindowOpen = true
        openWindowAction?(id: "track-montage")
        AppKitBridge.activate()
    }

    func openSettingsWindow(store: StateStore, driveController: DriveController, pane: SettingsCategory? = nil) {
        if let p = pane { store.selectedSettingsPane = p }
        openWindowAction?(id: "settings")
    }

    func openUserManualWindow() {
        openWindowAction?(id: "user-manual")
        AppKitBridge.activate()
    }

    func startGuidedTutorialOnMainWorkspace(_ tutorial: GuidedTutorialID) {
        openMainWindow()
        AppKitBridge.activate()
        TutorialController.shared.start(tutorial, store: store, driveController: driveController)
    }
}

// MARK: - Scene Setup

/// Applied to every window: hands the window actions to `WindowRouter`, reads Reduce
/// Motion, and on first appearance checks whether the last session ended in a crash.
struct SceneActionBinder: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .modifier(ReduceMotionReader())
            .onAppear {
                AppKitBridge.becomeRegularApp()
                AppKitBridge.activate()
                WindowRouter.shared.bindSceneActions(openWindow: openWindow, dismissWindow: dismissWindow)
                CrashRecoveryController.shared.evaluateLaunchStateAndHydrateIfClean(store: WindowRouter.shared.store)
            }
            .onChange(of: scenePhase) { _, phase in
                let active = (phase == .active)
                NotificationCenter.default.post(name: active ? OSDesktopBridge.didBecomeActiveNotification : OSDesktopBridge.didResignActiveNotification, object: nil)
            }
    }
}
