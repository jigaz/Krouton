import SwiftUI

// MARK: - App and Scenes

/// The app's scenes: the main window, Settings, the Phase Scope window (one per drive), the
/// Track Montage Editor, the user manual and the menu bar item. `WindowRouter.shared`
/// owns the state store and the drive controller they all share. Started by `KroutonEntryPoint` when
/// Krouton isn't run as a command-line tool.
struct KroutonApp: App {
    // periphery:ignore - the adaptor installs the delegate; nothing reads the property.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var wm = WindowRouter.shared

    init() {
        AppKitBridge.becomeRegularApp()
        WidgetBridge.start()
        CloudDocuments.shared.lookUp()
        MemoryPressureRelief.shared.start()
    }

    /// The menu bar item is there always, never, or only while something runs.
    private var menuBarStatusShown: Binding<Bool> {
        let shown: Bool
        switch wm.store.menuBarStatusMode {
        case .always: shown = true
        case .never: shown = false
        // Only the running flags, so the scene isn't rebuilt at every progress tick.
        case .whileWorking: shown = LiveStatus.isAnythingRunning(store: wm.store, driveController: wm.driveController)
        }
        return .constant(shown)
    }

    var body: some Scene {
        Window("Krouton", id: "main") {
            MainWorkspaceView(store: wm.store, driveController: wm.driveController)
                .modifier(SceneActionBinder())
        }
        .defaultSize(width: 1380, height: 880)
        .commands {
            WorkspaceCommands(wm: wm)
        }

        // The one Settings window. Krouton › Settings… (⌘,) opens it through `WorkspaceCommands`,
        // which replaces the app-settings menu item, so there is no separate `Settings {}` scene.
        // An ordinary window: resizable both ways down to the content's minimum size, with the
        // zoom and full-screen buttons. It opens at 1120 × 720 the first time; macOS then keeps
        // the size and position the owner leaves it at.
        Window("Krouton Settings", id: "settings") {
            SettingsWindowView(store: wm.store, driveController: wm.driveController)
                .modifier(SceneActionBinder())
        }
        .defaultSize(width: 1120, height: 720)
        .windowResizability(.contentMinSize)

        WindowGroup("Phase Scope", id: "phase-scope", for: String.self) { $driveID in
            let targetID = driveID ?? "network-spool-drive"
            FloatingPhaseScopeView(
                driveID: targetID,
                store: wm.store,
                driveController: wm.driveController,
                onDockInline: { WindowRouter.shared.closeFloatingPhaseScopeWindow(driveID: targetID) }
            )
            .modifier(SceneActionBinder())
            .onDisappear { wm.driveController.setFloatingScopeOpen(for: targetID, isOpen: false, keepInlineVisible: true) }
        }
        .defaultSize(width: 780, height: 520)

        Window("Track Montage Editor", id: "track-montage") {
            MontageFloatingWindowView(store: wm.store)
                .modifier(SceneActionBinder())
        }
        .defaultSize(width: 960, height: 280)

        Window("Krouton User Manual", id: "user-manual") {
            UserManualWindowView(store: wm.store)
                .modifier(SceneActionBinder())
        }
        .defaultSize(width: 980, height: 660)

        MenuBarExtra(isInserted: menuBarStatusShown) {
            MenuBarStatusView(store: wm.store, driveController: wm.driveController)
        } label: {
            MenuBarStatusLabel(store: wm.store, driveController: wm.driveController)
        }
        .menuBarExtraStyle(.window)
    }
}
