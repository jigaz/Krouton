import AudioToolbox
import DriveKit
import Foundation
import ImageIO
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers
import os

// MARK: - Main Window: Dropped Files, Open Panel and Project Sheets

extension MainWorkspaceView {
    func promptToAddFiles() {
        let spec = store.activeFormatSpec()
        let exts = spec.allowedFileExtensions
        var types: [UTType] = exts.compactMap { UTType(filenameExtension: $0) }
        if spec.allowsDirectorySelection {
            types.append(.folder)
        }
        if types.isEmpty {
            types = spec.allowsDirectorySelection ? [.item, .folder] : [.item]
        }
        StageImporterBridge.shared.presentImporter(
            allowedTypes: types,
            allowsMultiple: (spec.id != "image-burn" && spec.filterGroup != .console)
        )
    }

    func triggerDropRejectShake() {
        dropRejectShakePhase = 1.0
        withAnimation(kroutonMotion(.easeOut(duration: 0.42))) {
            dropRejectShakePhase = 0.0
        }
    }

    func handleFinderDrop(providers: [NSItemProvider]) -> Bool {
        let matching = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !matching.isEmpty else { return false
}

        let group = DispatchGroup()
        let collectedURLs = OSAllocatedUnfairLock(initialState: [URL]())

        for provider in matching {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let resolvedURL: URL? = {
                    if let data = item as? Data {
                        return URL(dataRepresentation: data, relativeTo: nil)
                    } else if let url = item as? URL {
                        return url
                    }
                    return nil
                }()
                if let url = resolvedURL {
                    collectedURLs.withLock { $0.append(url) }
                }
            }
        }
        group.notify(queue: .main) {
            let beforeReject = store.rejectedDropNotice
            let staging = store.addStagedURLs(collectedURLs.withLock { $0 })
            Task { @MainActor in
                await staging.value
                if store.rejectedDropNotice != nil && store.rejectedDropNotice != beforeReject {
                    triggerDropRejectShake()
                }
            }
        }
        return true
    }

    @ViewBuilder
    func splitColumnsLayout(windowSize: CGSize) -> some View {
        let totalW = windowSize.width
        let minLeftW: CGFloat = 182
        let maxLeftW: CGFloat = 340
        let minCenterW: CGFloat = 345
        let minRightW: CGFloat = 262
        let maxRightW: CGFloat = 440
        let splittersW: CGFloat = (isLeftSidebarCollapsed ? 0 : 11) + (isRightSidebarCollapsed ? 0 : 11)
        let effectiveRightRef = isRightSidebarCollapsed ? 0 : max(minRightW, rightColumnLiveWidth)
        let maxAllowedLeft = max(minLeftW, min(maxLeftW, totalW - effectiveRightRef - minCenterW - splittersW))
        let clampedLeft = min(max(minLeftW, leftColumnLiveWidth), maxAllowedLeft)
        let drawLeftW: CGFloat = isLeftSidebarCollapsed ? 0 : clampedLeft
        let maxAllowedRight = max(minRightW, min(maxRightW, totalW - drawLeftW - minCenterW - splittersW))
        let clampedRight = min(max(minRightW, rightColumnLiveWidth), maxAllowedRight)
        let drawRightW: CGFloat = isRightSidebarCollapsed ? 0 : clampedRight
        let centerLiveW = max(0, totalW - drawLeftW - drawRightW - splittersW)

        HStack(spacing: 0) {
            if !isLeftSidebarCollapsed {
                FormatChooserColumnView(store: store, driveController: driveController)
                    .frame(width: clampedLeft)
                    .frame(maxHeight: .infinity)
                    .clipped()
                    .transition(.move(edge: .leading))

                leftColumnSplitter(totalW: totalW, clampedLeft: clampedLeft, drawRightW: drawRightW, minCenterW: minCenterW)
            }

            centerAdaptableWorkspace
                .frame(width: centerLiveW)
                .frame(maxHeight: .infinity)
                .clipped()

            if !isRightSidebarCollapsed {
                rightColumnSplitter(totalW: totalW, drawLeftW: drawLeftW, clampedRight: clampedRight, minRightW: minRightW, minCenterW: minCenterW)

                DestinationRackColumnView(
                    store: store,
                    driveController: driveController,
                    primarySelectedDrive: primarySelectedDrive
                )
                .frame(width: clampedRight)
                .frame(maxHeight: .infinity)
                .clipped()
                .transition(.move(edge: .trailing))
            }
        }
        .frame(width: totalW, alignment: .leading)
        .environment(\.kroutonLayout, windowLayout ?? .regular)
        .coordinateSpace(name: "KroutonSplitSpace")
        .overlay {
            TutorialOverlayView(
                store: store,
                driveController: driveController,
                leftWidth: drawLeftW,
                centerWidth: centerLiveW,
                rightWidth: drawRightW,
                totalSize: windowSize
            )
        }
        // Every width change counts, a window resize as much as a splitter drag. The sizes keep
        // the gap between their breakpoints (`WindowLayout`), so labels don't flicker.
        .onAppear {
            windowLayout = .forWidths(sidebar: clampedLeft, workspace: centerLiveW, queue: clampedRight, previous: nil)
        }
        .onChange(of: [clampedLeft, centerLiveW, clampedRight]) { _, widths in
            let next = WindowLayout.forWidths(sidebar: widths[0], workspace: widths[1], queue: widths[2], previous: windowLayout)
            guard next != windowLayout else { return }
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) { windowLayout = next }
        }
    }

    private func leftColumnSplitter(totalW: CGFloat, clampedLeft: CGFloat, drawRightW: CGFloat, minCenterW: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(Color.primary.opacity(0.10)).frame(width: 1)
            Capsule().fill(Color.secondary.opacity(0.45)).frame(width: 3, height: 28)
        }
        .frame(width: 11)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { val in
                    if leftSidebarDragStartWidth == nil { leftSidebarDragStartWidth = clampedLeft }
                    let startW = leftSidebarDragStartWidth ?? clampedLeft
                    let maxL = max(182, min(340, totalW - drawRightW - minCenterW - 22))
                    let newW = min(max(182, startW + val.translation.width), maxL)
                    var tx = Transaction(); tx.disablesAnimations = true
                    withTransaction(tx) {
                        leftColumnLiveWidth = newW
                    }
                }
                .onEnded { _ in
                    leftColumnLiveWidth = clampedLeft
                    leftSidebarDragStartWidth = nil
                }
        )
    }

    private func rightColumnSplitter(totalW: CGFloat, drawLeftW: CGFloat, clampedRight: CGFloat, minRightW: CGFloat, minCenterW: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(Color.primary.opacity(0.10)).frame(width: 1)
            Capsule().fill(Color.secondary.opacity(0.45)).frame(width: 3, height: 28)
        }
        .frame(width: 11)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { val in
                    if rightSidebarDragStartWidth == nil { rightSidebarDragStartWidth = clampedRight }
                    let startW = rightSidebarDragStartWidth ?? clampedRight
                    let maxR = max(minRightW, min(440, totalW - drawLeftW - minCenterW - 22))
                    let newW = min(max(minRightW, startW - val.translation.width), maxR)
                    var tx = Transaction(); tx.disablesAnimations = true
                    withTransaction(tx) {
                        rightColumnLiveWidth = newW
                    }
                }
                .onEnded { _ in
                    rightColumnLiveWidth = clampedRight
                    rightSidebarDragStartWidth = nil
                }
        )
    }
}


struct ProjectSheetModifier: ViewModifier {
    var store: StateStore
    var driveController: DriveController
    var bridge = ProjectDialogBridge.shared

    func body(content: Content) -> some View {
        content
            .fileExporter(
                isPresented: Bindable(bridge).isShowingExporter,
                document: bridge.exportDocument,
                contentType: .kroutonProject,
                defaultFilename: bridge.defaultFilename
            ) { result in
                if case .success(let url) = result {
                    store.finishSavingProject(at: url)
                }
            }
            .fileImporter(
                isPresented: Bindable(bridge).isShowingImporter,
                allowedContentTypes: [.kroutonProject, .json],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    store.openProjectFile(at: url, driveController: driveController)
                }
            }
            .modifier(ProjectDialogFolder())
    }
}

/// Starts Open Project and Save Project in Krouton's iCloud Drive folder when that's turned on
/// (macOS 15 and later; earlier, the dialogs start where macOS last left them).
private struct ProjectDialogFolder: ViewModifier {
    var cloud = CloudDocuments.shared

    func body(content: Content) -> some View {
        if #available(macOS 15, *), let folder = cloud.dialogFolder {
            content.fileDialogDefaultDirectory(folder)
        } else {
            content
        }
    }
}
