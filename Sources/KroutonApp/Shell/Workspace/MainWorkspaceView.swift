import AudioToolbox
import DriveKit
import Foundation
import ImageIO
import NetworkSpool
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Main Workspace View

struct MainWorkspaceView: View {
    var store: StateStore
    var driveController: DriveController

    @State var leftColumnLiveWidth: CGFloat = 196
    @State var rightColumnLiveWidth: CGFloat = 315
    @State var leftSidebarDragStartWidth: CGFloat? = nil
    @State var rightSidebarDragStartWidth: CGFloat? = nil
    @State var dropRejectShakePhase: CGFloat = 0
    @State var isLeftSidebarCollapsed: Bool = false
    @State var isRightSidebarCollapsed: Bool = false
    /// The side column that stays when the window has room for only one.
    @State var sideColumnKeptWhenCrowded: MainWindowColumns.Side = .queue
    /// The columns as last drawn, for the toolbar toggles; nil until the first layout.
    @State var drawnColumns: MainWindowColumns? = nil
    /// The columns' sizes, published to them as `\.kroutonLayout`; nil until the first layout.
    @State var windowLayout: WindowLayout? = nil
    @State var isDropTargeted: Bool = false

    var primarySelectedDrive: OpticalDriveInfo? {
        if let firstBurnerCard = store.destinationQueue.first(where: { $0.kind == .physicalBurner }),
           let match = driveController.driveForID(firstBurnerCard.targetDriveID) {
            return match
        }
        return driveController.selectedDrive ?? driveController.availableDrives.first
    }

    var activeDiscCapacityBytes: Int64 {
        if let drive = primarySelectedDrive, drive.isMediaPresent, drive.freeBytes > 0 {
            return drive.freeBytes
        }
        if SpanningDiscMedium.supportsTargetDiscSizeSelection(forFormatID: store.selectedTaskID) {
            return store.resolvedDataDiscMedium(forFormatID: store.selectedTaskID).maxPayloadBytes
        }
        let activeSpec = store.discFormats.first(where: { $0.id == store.selectedTaskID })
        let gb = activeSpec?.capacityGB ?? 4.7
        return Int64(gb * 1_000_000_000.0)
    }

    var body: some View {
        mainContentStack
            // The narrowest window still fits the workspace and the destination queue at their
            // minimums; below the room for all three columns, a side column steps aside.
            .frame(minWidth: CGFloat(MainWindowColumns.minimumWindowWidth), idealWidth: 1380, minHeight: 720, idealHeight: 880)
            .background(store.enableSecondaryAccentUITints ? store.activeAccent.opacity(0.11) : Color.clear)
            .background(Color.kroutonWindowSurface)
            .preferredColorScheme(store.resolvedColorScheme)
            // Each sound Krouton plays comes with a trackpad haptic (HapticPulse).
            .sensoryFeedback(trigger: HapticPulse.shared.event) { _, event in HapticPulse.feedback(for: event.role) }
            .environment(\.locale, store.activeLocale)
            .tint(store.activeAccent)
            .onAppear {
                store.reconcileUniqueDriveAssignments(driveController: driveController)
                store.refreshMountedAudioCD(drives: driveController.availableDrives)
            }
            .onChange(of: driveController.availableDrives) { _, drives in
                store.reconcileUniqueDriveAssignments(driveController: driveController)
                store.refreshMountedAudioCD(drives: drives)
            }
            .onChange(of: store.selectedTaskID) { _, _ in store.reconcileUniqueDriveAssignments(driveController: driveController) }
            .onChange(of: store.selectedCategory) { _, _ in store.reconcileUniqueDriveAssignments(driveController: driveController) }
            .sheet(item: Bindable(driveController).completionReport) { report in
                MasteringReportSheet(report: report, accent: store.activeAccent, showsExpertDetail: store.showsExpertDetail) {
                    driveController.completionReport = nil
                }
            }
            .modifier(StageImporterModifier(store: store))
            .modifier(ProjectSheetModifier(store: store, driveController: driveController))
            .modifier(HybridLBALayoutSheetModifier(store: store))
            .modifier(EraseConfirmationModifier(store: store, driveController: driveController, host: .mainWindow))
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("krouton.toggleLeftSidebar"))) { _ in
                toggleSideColumn(.sidebar)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("krouton.toggleRightSidebar"))) { _ in
                toggleSideColumn(.queue)
            }
    }

    private var mainContentStack: some View {
        VStack(spacing: 0) {
            topProToolbar
            Divider()
            CrashRecoveryBannerView(store: store)
            GeometryReader { windowGeo in
                splitColumnsLayout(windowSize: windowGeo.size)
            }
        }
    }

    var topProToolbar: some View {
        HStack(spacing: 14) {
            Button {
                toggleSideColumn(.sidebar)
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(!isSidebarShown ? store.activeAccent : .secondary)
                    .padding(6)
                    .background(Color.primary.opacity(!isSidebarShown ? 0.12 : 0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help("Toggle Left Format Chooser Sidebar (^⌘S)")

            HStack(spacing: 9) {
                BrandLogoView(size: 26, tintColor: store.enableSecondaryAccentUITints ? store.activeAccent : nil)
                VStack(alignment: .leading, spacing: 1) {
                    Text(KroutonL10n.tr("KROUTON"))
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                    // The drive status line is expert detail: the destination cards say what a
                    // normal user needs (no drive, which burner, its disc).
                    if store.showsExpertDetail {
                        Group {
                            if driveController.availableDrives.isEmpty {
                                Text("No optical drive connected • Save disc images or burn on a Krouton Server")
                            } else {
                                Text("\(driveController.availableDrives.count) Optical Drive(s) Online • \(driveController.hardwareStatusLog)")
                            }
                        }
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(store.enableSecondaryAccentUITints ? store.activeSecondaryAccent.opacity(0.90) : Color.secondary)
                        .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 10) {
                toolbarManualAndToursMenu

                Button {
                    WindowRouter.shared.openSettingsWindow(store: store)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "gearshape.fill")
                        Text(KroutonL10n.tr("Settings..."))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(store.uiSecondaryAccent.opacity(0.18))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(store.uiSecondaryAccent.opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    toggleSideColumn(.queue)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sidebar.right")
                        if !isQueueShown && !driveController.availableDrives.isEmpty {
                            Text("\(driveController.availableDrives.count)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(store.activeAccent)
                                .foregroundStyle(store.activeOnAccentText)
                                .clipShape(Capsule())
                        }
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(!isQueueShown ? store.activeAccent : .secondary)
                    .padding(6)
                    .background(Color.primary.opacity(!isQueueShown ? 0.12 : 0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Toggle Right Destination Queue Sidebar (⌥⌘S)")
            }
            // The buttons keep their size; the drive status line truncates first.
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(store.enableSecondaryAccentUITints ? store.activeAccent.opacity(0.14) : Color.clear)
        .background(.ultraThinMaterial)
    }

    private var toolbarManualAndToursMenu: some View {
        Menu {
            Button {
                WindowRouter.shared.openUserManualWindow()
            } label: {
                Label(KroutonL10n.tr("Krouton User Manual & Search..."), systemImage: "book.closed.fill")
            }
            Divider()
            ForEach(GuidedTutorialID.allCases) { tour in
                Button {
                    TutorialController.shared.start(tour, store: store, driveController: driveController)
                } label: {
                    Label(verbatim: tour.title, systemImage: tour.sfSymbol)
                }
            }
            if TutorialController.shared.isRunning {
                Divider()
                Button(role: .destructive) {
                    TutorialController.shared.stop()
                } label: {
                    Label(KroutonL10n.tr("Exit Active Guided Tutorial"), systemImage: "xmark.circle")
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "questionmark.circle.fill")
                Text(KroutonL10n.tr("Manual & Tours"))
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.08))
            .clipShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    var centerAdaptableWorkspace: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                switch store.selectedCategory {
                case .burn:
                    BurnWorkspaceView(
                        store: store,
                        primarySelectedDrive: primarySelectedDrive,
                        isDropTargeted: $isDropTargeted,
                        onPromptToAddFiles: promptToAddFiles,
                        onHandleFinderDrop: handleFinderDrop(providers:)
                    )
                    .offset(x: sin(dropRejectShakePhase * .pi * 4) * 8)
                case .depot:
                    DepotWorkspaceView(store: store)
                case .copy:
                    CopyAndRipWorkspaceView(
                        store: store,
                        primarySelectedDrive: primarySelectedDrive
                    )
                case .label:
                    DiscLabelWorkspaceView(store: store)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if store.selectedCategory != .label {
                CapacityBarView(store: store, activeDiscCapacityBytes: activeDiscCapacityBytes, primarySelectedDrive: primarySelectedDrive)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
