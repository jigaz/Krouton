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

    /// The columns for a window `width` points wide; see `MainWindowColumns`.
    func fittedColumns(width: CGFloat) -> MainWindowColumns {
        MainWindowColumns.fit(
            width: Double(width),
            wantsSidebar: !isLeftSidebarCollapsed,
            wantsQueue: !isRightSidebarCollapsed,
            preferredSidebar: Double(leftColumnLiveWidth),
            preferredQueue: Double(rightColumnLiveWidth),
            keeps: sideColumnKeptWhenCrowded
        )
    }

    @ViewBuilder
    func splitColumnsLayout(windowSize: CGSize) -> some View {
        let totalW = windowSize.width
        let columns = fittedColumns(width: totalW)
        let leftW = CGFloat(columns.sidebar)
        let rightW = CGFloat(columns.queue)
        let centerW = CGFloat(columns.workspace)

        HStack(spacing: 0) {
            if columns.showsSidebar {
                FormatChooserColumnView(store: store, driveController: driveController)
                    .frame(width: leftW)
                    .frame(maxHeight: .infinity)
                    .clipped()
                    .transition(.move(edge: .leading))

                leftColumnSplitter(drawnWidth: leftW)
            }

            // Leading alignment: should a view ever ask for more than the workspace has, it
            // runs past the trailing edge rather than losing its leading edge.
            centerAdaptableWorkspace
                .frame(width: centerW, alignment: .topLeading)
                .frame(maxHeight: .infinity)
                .clipped()

            if columns.showsQueue {
                rightColumnSplitter(drawnWidth: rightW)

                DestinationRackColumnView(
                    store: store,
                    driveController: driveController,
                    primarySelectedDrive: primarySelectedDrive
                )
                .frame(width: rightW)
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
                leftWidth: CGFloat(columns.drawnSidebar),
                centerWidth: centerW,
                rightWidth: CGFloat(columns.drawnQueue),
                totalSize: windowSize
            )
        }
        // Every width change counts, a window resize as much as a splitter drag. The sizes keep
        // the gap between their breakpoints (`WindowLayout`), so labels don't flicker.
        .onAppear {
            drawnColumns = columns
            windowLayout = .forWidths(sidebar: columns.sidebar, workspace: columns.workspace, queue: columns.queue, previous: nil)
        }
        .onChange(of: columns) { _, next in
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                drawnColumns = next
                let layout = WindowLayout.forWidths(sidebar: next.sidebar, workspace: next.workspace, queue: next.queue, previous: windowLayout)
                if layout != windowLayout { windowLayout = layout }
            }
        }
    }

    // MARK: - Splitters

    /// Drags clamp only to the column's own range; `MainWindowColumns` keeps the workspace at
    /// its minimum, and the drag's end settles on the width actually drawn.
    private func leftColumnSplitter(drawnWidth: CGFloat) -> some View {
        splitterHandle
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { val in
                        if leftSidebarDragStartWidth == nil { leftSidebarDragStartWidth = drawnWidth }
                        let startW = leftSidebarDragStartWidth ?? drawnWidth
                        let range = MainWindowColumns.sidebarRange
                        let newW = min(max(CGFloat(range.lowerBound), startW + val.translation.width), CGFloat(range.upperBound))
                        var tx = Transaction(); tx.disablesAnimations = true
                        withTransaction(tx) { leftColumnLiveWidth = newW }
                    }
                    .onEnded { _ in
                        leftColumnLiveWidth = drawnWidth
                        leftSidebarDragStartWidth = nil
                    }
            )
    }

    private func rightColumnSplitter(drawnWidth: CGFloat) -> some View {
        splitterHandle
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { val in
                        if rightSidebarDragStartWidth == nil { rightSidebarDragStartWidth = drawnWidth }
                        let startW = rightSidebarDragStartWidth ?? drawnWidth
                        let range = MainWindowColumns.queueRange
                        let newW = min(max(CGFloat(range.lowerBound), startW - val.translation.width), CGFloat(range.upperBound))
                        var tx = Transaction(); tx.disablesAnimations = true
                        withTransaction(tx) { rightColumnLiveWidth = newW }
                    }
                    .onEnded { _ in
                        rightColumnLiveWidth = drawnWidth
                        rightSidebarDragStartWidth = nil
                    }
            )
    }

    private var splitterHandle: some View {
        ZStack {
            Rectangle().fill(Color.primary.opacity(0.10)).frame(width: 1)
            Capsule().fill(Color.secondary.opacity(0.45)).frame(width: 3, height: 28)
        }
        .frame(width: CGFloat(MainWindowColumns.splitter))
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    // MARK: - Side Column Toggles

    /// Whether the format sidebar is drawn now, including when it stepped aside for room.
    var isSidebarShown: Bool { drawnColumns?.showsSidebar ?? !isLeftSidebarCollapsed }
    /// Whether the destination queue is drawn now.
    var isQueueShown: Bool { drawnColumns?.showsQueue ?? !isRightSidebarCollapsed }

    /// The toolbar buttons and ⌃⌘S / ⌥⌘S: hide a column that is showing; show one that is
    /// hidden, also one that stepped aside for room, which then makes the other step aside.
    func toggleSideColumn(_ side: MainWindowColumns.Side) {
        withAnimation(kroutonMotion(.spring(response: 0.32, dampingFraction: 0.78))) {
            switch side {
            case .sidebar:
                if isSidebarShown {
                    isLeftSidebarCollapsed = true
                } else {
                    isLeftSidebarCollapsed = false
                    sideColumnKeptWhenCrowded = .sidebar
                }
            case .queue:
                if isQueueShown {
                    isRightSidebarCollapsed = true
                } else {
                    isRightSidebarCollapsed = false
                    sideColumnKeptWhenCrowded = .queue
                }
            }
        }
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
