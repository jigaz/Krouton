import DriveKit
import Foundation
import Observation
import OpticalCore
import SwiftUI

// MARK: - Guided Tours

extension Notification.Name {
    /// Posted by the multi-disc tour's "Show the Sector Map" step; the data workspace opens its
    /// LBA Sector Map popover next to the highlighted deck. (The View menu item uses a sheet.)
    static let kroutonTourShowSectorMap = Notification.Name("krouton.tour.showSectorMap")
}

/// The part of the main window a tour step highlights.
enum TutorialTargetZone: String, Sendable, Equatable {
    case leftFormatSidebar
    case centerMasteringDeck
    case centerWorkspaceBody
    case centerCapacityBar
    case rightBurnerPool
}

/// The guided tours in Help › Guided Tours. The raw values are identifiers, never shown.
enum GuidedTutorialID: String, CaseIterable, Identifiable, Sendable {
    case redBookCrossfade = "red-book-crossfade"
    case multiBurnerPool = "multi-burner-pool"
    case multiDiscSpanning = "multi-disc-spanning"
    case polarLabelStudio = "polar-label-studio"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .redBookCrossfade: return KroutonL10n.tr("Audio CDs and Crossfades")
        case .multiBurnerPool: return KroutonL10n.tr("Burning on Several Burners")
        case .multiDiscSpanning: return KroutonL10n.tr("Data Across Several Discs")
        case .polarLabelStudio: return KroutonL10n.tr("Designing a Disc Label")
        }
    }

    var subtitle: String {
        switch self {
        case .redBookCrossfade: return KroutonL10n.tr("Add CD-Text, shape the fade between two tracks while you listen, and burn.")
        case .multiBurnerPool: return KroutonL10n.tr("Burn copies on several burners at once, and choose how the waiting discs are handed out.")
        case .multiDiscSpanning: return KroutonL10n.tr("Split a large folder across discs, each with a checksum manifest, and resume a set after a quit.")
        case .polarLabelStudio: return KroutonL10n.tr("Let Auto Label lay out the label from the disc, add curved text and shapes, and export at true size for your printer.")
        }
    }

    var sfSymbol: String {
        switch self {
        case .redBookCrossfade: return "waveform.path.ecg.rectangle.fill"
        case .multiBurnerPool: return "externaldrive.connected.to.line.below.fill"
        case .multiDiscSpanning: return "square.stack.3d.up.fill"
        case .polarLabelStudio: return "printer.dotmatrix.fill"
        }
    }
}

/// One step of a tour: what to highlight, what to say, and the optional button that does the
/// step's action for you (`performLiveStepAction`). The text is already localized: `steps(for:)`
/// passes each literal through `KroutonL10n.tr`, so the String Catalog holds it.
struct GuidedTutorialStep: Identifiable, Sendable, Equatable {
    let id: Int
    let zone: TutorialTargetZone
    let headline: String
    let body: String
    let shortcutHint: String
    let actionButtonTitle: String?
}

/// Runs a guided tour: holds the tour and step on screen, switches the main window to the
/// workspace each step talks about, and performs a step's action when its button is pressed.
/// `TutorialOverlayView` draws the highlight and the step's text.
@Observable
@MainActor
final class TutorialController {
    static let shared = TutorialController()

    var activeTutorial: GuidedTutorialID? = nil
    var currentStepIndex: Int = 0

    var isRunning: Bool { activeTutorial != nil }

    var activeSteps: [GuidedTutorialStep] {
        guard let activeTutorial else { return [] }
        return Self.steps(for: activeTutorial)
    }

    var currentStep: GuidedTutorialStep? {
        let list = activeSteps
        guard list.indices.contains(currentStepIndex) else { return nil }
        return list[currentStepIndex]
    }

    func start(_ tutorial: GuidedTutorialID, store: StateStore, driveController: DriveController) {
        activeTutorial = tutorial
        currentStepIndex = 0
        applyWorkspaceContextForCurrentStep(store: store, driveController: driveController)
    }

    func nextStep(store: StateStore, driveController: DriveController) {
        let list = activeSteps
        if currentStepIndex + 1 < list.count {
            currentStepIndex += 1
            applyWorkspaceContextForCurrentStep(store: store, driveController: driveController)
        } else {
            stop()
        }
    }

    func previousStep(store: StateStore, driveController: DriveController) {
        if currentStepIndex > 0 {
            currentStepIndex -= 1
            applyWorkspaceContextForCurrentStep(store: store, driveController: driveController)
        }
    }

    func stop() {
        activeTutorial = nil
        currentStepIndex = 0
    }

    func performLiveStepAction(store: StateStore, driveController: DriveController) {
        guard let tut = activeTutorial else { return }
        switch (tut, currentStepIndex) {
        case (.redBookCrossfade, 1):
            NotificationCenter.default.post(name: .kroutonMenuInspectAudioCue, object: nil)
        case (.redBookCrossfade, 2):
            WindowRouter.shared.openTrackMontageWindow()
        case (.multiBurnerPool, 1):
            store.setPoolTotalCopies(max(4, store.poolTotalCopies + 2), driveController: driveController)
        case (.multiBurnerPool, 2):
            store.autoLoadNextDiscBatchMode.toggle()
        case (.multiDiscSpanning, 1):
            NotificationCenter.default.post(name: .kroutonTourShowSectorMap, object: nil)
        case (.polarLabelStudio, 1):
            store.labelShowAlignmentGrid.toggle()
        default:
            break
        }
    }

    private func applyWorkspaceContextForCurrentStep(store: StateStore, driveController: DriveController) {
        guard let tut = activeTutorial else { return }
        switch tut {
        case .redBookCrossfade:
            store.selectedCategory = .burn
            store.selectedTaskID = FormatID.cdDA.rawValue
            store.syncDefaultDestinationForCategory(.burn, taskID: FormatID.cdDA.rawValue, driveController: driveController)
        case .multiBurnerPool:
            store.selectedCategory = .burn
            if store.poolTotalCopies < 3 {
                store.setPoolTotalCopies(4, driveController: driveController)
            }
        case .multiDiscSpanning:
            store.selectedCategory = .burn
            store.selectedTaskID = FormatID.dataHybrid.rawValue
            store.syncDefaultDestinationForCategory(.burn, taskID: FormatID.dataHybrid.rawValue, driveController: driveController)
        case .polarLabelStudio:
            store.selectedCategory = .label
            store.selectedTaskID = "label-manual"
        }
    }

    static func steps(for tutorial: GuidedTutorialID) -> [GuidedTutorialStep] {
        switch tutorial {
        case .redBookCrossfade:
            return [
                GuidedTutorialStep(
                    id: 0,
                    zone: .leftFormatSidebar,
                    headline: KroutonL10n.tr("1. Choose Audio CD"),
                    body: KroutonL10n.tr("Choose Red Book Audio CD in the Format Chooser, or press ⌃⌘2. Audio CDs are 44.1 kHz, 16-bit stereo, timed in frames of 1/75 of a second."),
                    shortcutHint: KroutonL10n.tr("⌃⌘2 • Red Book Audio CD"),
                    actionButtonTitle: nil
                ),
                GuidedTutorialStep(
                    id: 1,
                    zone: .centerMasteringDeck,
                    headline: KroutonL10n.tr("2. Add CD-Text and Check the Cue Sheet"),
                    body: KroutonL10n.tr("Enter the album title, the artist and, if you have one, the UPC/EAN barcode. Krouton writes them as CD-Text, which many players show. The cue sheet lists what will go on the disc."),
                    shortcutHint: KroutonL10n.tr("⌃⌘U • Inspect Cue Sheet"),
                    actionButtonTitle: KroutonL10n.tr("Show the Cue Sheet")
                ),
                GuidedTutorialStep(
                    id: 2,
                    zone: .centerWorkspaceBody,
                    headline: KroutonL10n.tr("3. Shape a Crossfade"),
                    body: KroutonL10n.tr("Choose Crossfade on a transition to open the Track Montage Editor. It shows the end of one track and the start of the next over 5 seconds. Click near a curve to add a handle, and drag it while you listen."),
                    shortcutHint: KroutonL10n.tr("⇧⌘M • Track Montage Editor"),
                    actionButtonTitle: KroutonL10n.tr("Open the Track Montage Editor")
                ),
                GuidedTutorialStep(
                    id: 3,
                    zone: .rightBurnerPool,
                    headline: KroutonL10n.tr("4. Set the Burner and Burn"),
                    body: KroutonL10n.tr("On the burner's card, choose a write speed and turn on Verify to read the disc back after the burn. Raise the copy count to burn the same disc on several burners."),
                    shortcutHint: KroutonL10n.tr("⌘B • Run Destination Queue"),
                    actionButtonTitle: nil
                )
            ]
        case .multiBurnerPool:
            return [
                GuidedTutorialStep(
                    id: 0,
                    zone: .rightBurnerPool,
                    headline: KroutonL10n.tr("1. Burners Above, Waiting Discs Below"),
                    body: KroutonL10n.tr("The right-hand column has two parts. Above the line is one card for each connected burner. Below it is the waiting pool: the copies or discs that no burner has taken yet."),
                    shortcutHint: KroutonL10n.tr("⇧⌘D • Add Destination Card"),
                    actionButtonTitle: nil
                ),
                GuidedTutorialStep(
                    id: 1,
                    zone: .rightBurnerPool,
                    headline: KroutonL10n.tr("2. Queue Several Copies"),
                    body: KroutonL10n.tr("Raise the copy count on a burner card. Each burner takes one copy; the rest wait in the pool below the line."),
                    shortcutHint: KroutonL10n.tr("1× to 99× • Copies"),
                    actionButtonTitle: KroutonL10n.tr("Add 2 Copies")
                ),
                GuidedTutorialStep(
                    id: 2,
                    zone: .rightBurnerPool,
                    headline: KroutonL10n.tr("3. Auto-Assign or Ask Each Time"),
                    body: KroutonL10n.tr("With Auto-Assign, a burner that finishes takes the next waiting disc once a blank is in. With Ask / Manual, you approve each one. Click ↑ on a waiting disc to move it to a burner now."),
                    shortcutHint: KroutonL10n.tr("Auto-Assign / Ask / Manual"),
                    actionButtonTitle: KroutonL10n.tr("Turn Auto-Load On or Off")
                ),
                GuidedTutorialStep(
                    id: 3,
                    zone: .rightBurnerPool,
                    headline: KroutonL10n.tr("4. Watch Each Burner"),
                    body: KroutonL10n.tr("Each burner card has a Phase Scope that shows write speed, buffer fill and progress while it burns. Open it in its own window to see more."),
                    shortcutHint: KroutonL10n.tr("⌥⌘P • Phase Scope Window"),
                    actionButtonTitle: nil
                )
            ]
        case .multiDiscSpanning:
            return [
                GuidedTutorialStep(
                    id: 0,
                    zone: .leftFormatSidebar,
                    headline: KroutonL10n.tr("1. Choose a Data Disc"),
                    body: KroutonL10n.tr("Choose Hybrid Data or M-DISC in the Format Chooser. A hybrid disc reads on macOS, Windows and Linux."),
                    shortcutHint: KroutonL10n.tr("⌃⌘1 • Hybrid ISO-9660 + Joliet + UDF"),
                    actionButtonTitle: nil
                ),
                GuidedTutorialStep(
                    id: 1,
                    zone: .centerMasteringDeck,
                    headline: KroutonL10n.tr("2. See Where Things Go on the Disc"),
                    body: KroutonL10n.tr("The sector map shows where the parts of the disc start: the ISO 9660 volume descriptor at sector 16 and the UDF anchor at sector 256."),
                    shortcutHint: KroutonL10n.tr("⌃⌘L • Inspect LBA Layout"),
                    actionButtonTitle: KroutonL10n.tr("Show the Sector Map")
                ),
                GuidedTutorialStep(
                    id: 2,
                    zone: .centerCapacityBar,
                    headline: KroutonL10n.tr("3. More Than One Disc's Worth"),
                    body: KroutonL10n.tr("The capacity bar shows when the files are too big for one disc. Burn as Multi-Disc Set splits them across discs; each disc gets a checksum manifest and an index of the whole set."),
                    shortcutHint: KroutonL10n.tr("Capacity Bar"),
                    actionButtonTitle: nil
                ),
                GuidedTutorialStep(
                    id: 3,
                    zone: .rightBurnerPool,
                    headline: KroutonL10n.tr("4. A Set Survives a Quit"),
                    body: KroutonL10n.tr("Krouton copies the files before it burns, so changing the originals doesn't change the set, and records each disc as it goes. If Krouton quits halfway, the set resumes with its finished discs still finished."),
                    shortcutHint: KroutonL10n.tr("Burn as Multi-Disc Set"),
                    actionButtonTitle: nil
                )
            ]
        case .polarLabelStudio:
            return [
                GuidedTutorialStep(
                    id: 0,
                    zone: .leftFormatSidebar,
                    headline: KroutonL10n.tr("1. Open the Label Workspace"),
                    body: KroutonL10n.tr("Press ⌘4 to design a disc label at true size: 120 mm for standard discs, 80 mm for mini discs."),
                    shortcutHint: KroutonL10n.tr("⌘4 • Disc Label"),
                    actionButtonTitle: nil
                ),
                GuidedTutorialStep(
                    id: 1,
                    zone: .centerMasteringDeck,
                    headline: KroutonL10n.tr("2. Let Auto Label Start It"),
                    body: KroutonL10n.tr("Auto Label lays out the whole label from the disc: the title, the cover artwork framed around the hole, colors from that artwork, the track list, and the album and artist around the rim. With Apple Intelligence, a raw name such as SUMMER_2026_FINAL becomes a readable title first. The grid helps you keep things clear of the center hole."),
                    shortcutHint: KroutonL10n.tr("⌘' • 10 mm Alignment Grid"),
                    actionButtonTitle: KroutonL10n.tr("Show or Hide the Grid")
                ),
                GuidedTutorialStep(
                    id: 2,
                    zone: .centerWorkspaceBody,
                    headline: KroutonL10n.tr("3. Add Text and Shapes"),
                    body: KroutonL10n.tr("Use the tool rail on the left to add text that follows the curve of the disc, a gradient background, or shapes. Freehand strokes can snap to clean circles and polygons."),
                    shortcutHint: KroutonL10n.tr("⇧⌘L • Add Curved Text Layer"),
                    actionButtonTitle: nil
                ),
                GuidedTutorialStep(
                    id: 3,
                    zone: .centerMasteringDeck,
                    headline: KroutonL10n.tr("4. Export for Your Printer"),
                    body: KroutonL10n.tr("Export a PNG for your printer's disc software, or a 1:1 PDF with your tray's X and Y offsets applied."),
                    shortcutHint: KroutonL10n.tr("Export PNG • Export 1:1 PDF"),
                    actionButtonTitle: nil
                )
            ]
        }
    }
}
