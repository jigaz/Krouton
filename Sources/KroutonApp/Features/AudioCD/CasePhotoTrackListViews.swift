import AudioKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Reading a Photo

/// One "Read Track List from Photo…" at a time: reads the photo (`CasePhotoReader`) and turns
/// what it says into a proposal for the review sheet. Holds only text, and only until the sheet
/// closes.
@MainActor
@Observable
final class CasePhotoImport {
    var isReading = false
    var proposal: CasePhotoProposal?
    var problem: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    static func isPicture(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }

    func read(_ url: URL, into controller: AudioProjectController) {
        guard !isReading else { return }
        guard Self.isPicture(url) else {
            problem = KroutonL10n.tr("That file isn't a picture. Choose a photo or scan of the case, such as a JPEG, HEIC or PNG.")
            return
        }
        isReading = true
        problem = nil
        task = Task {
            await self.run(url, into: controller)
        }
    }

    private func run(_ url: URL, into controller: AudioProjectController) async {
        defer {
            isReading = false
            task = nil
        }
        do {
            let list = try await CasePhotoReader.readTrackList(from: url)
            guard !Task.isCancelled else { return }
            let project = controller.project
            proposal = CaseTrackListMatcher.proposal(for: list, tracks: project.tracks, albumTitle: project.albumTitle,
                                                     albumPerformer: project.albumPerformer)
        } catch CasePhotoReader.Failure.notAPicture {
            problem = KroutonL10n.tr("Krouton couldn't open that file as a picture.")
        } catch CasePhotoReader.Failure.noText {
            problem = KroutonL10n.tr("No text was found in the photo. Try a sharp photo taken straight on, in good light.")
        } catch {
            problem = KroutonL10n.tr("No track list was found in the photo. Try a sharp photo of just the back cover or the inlay.")
        }
    }

    /// The editor went away: stop waiting for a result and keep nothing.
    func cancel() {
        task?.cancel()
        task = nil
        isReading = false
        proposal = nil
    }
}

// MARK: - The Button

/// "Read Track List from Photo…" next to Tidy Titles: choose a photo of the case or back cover,
/// or drop one on the button. The titles it finds are shown for review before anything changes.
struct CasePhotoTrackListButton: View {
    var controller: AudioProjectController
    @State private var reader = CasePhotoImport()
    @State private var isChoosingPhoto = false
    @State private var isDropTargeted = false
    @State private var appliedTitleCount: Int? = nil

    var project: AudioProject { controller.project }

    var body: some View {
        Button {
            isChoosingPhoto = true
        } label: {
            if reader.isReading {
                Label("Reading Photo…", systemImage: "text.viewfinder").font(.caption.bold())
            } else {
                Label("Read Track List from Photo…", systemImage: "text.viewfinder").font(.caption.bold())
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(reader.isReading || !project.writeCDText || project.tracks.isEmpty)
        .help("Read the album, artist and track titles from a photo of the case or back cover, on this Mac. You can also drop a photo here. You check every title before anything changes, and Undo reverts it")
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .fileImporter(isPresented: $isChoosingPhoto, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            reader.read(url, into: controller)
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .sheet(item: Bindable(reader).proposal) { proposal in
            CasePhotoReviewSheet(proposal: proposal) { edited in
                appliedTitleCount = CaseTrackListMatcher.apply(edited, to: controller)
            }
        }
        .onDisappear { reader.cancel() }
        if let problem = reader.problem {
            Text(verbatim: problem)
                .font(.caption)
                .foregroundStyle(.orange)
                .lineLimit(2)
                .onChange(of: project.tracks.map(\.id)) { _, _ in reader.problem = nil }
        } else if appliedTitleCount != nil {
            Text("\(appliedTitleCount ?? 0) titles read from the photo")
                .kroutonReadout()
                .onChange(of: project.tracks.map(\.id)) { _, _ in appliedTitleCount = nil }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !reader.isReading, project.writeCDText, !project.tracks.isEmpty,
              let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) })
        else { return false }
        let reader = reader
        let controller = controller
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in reader.read(url, into: controller) }
        }
        return true
    }
}

// MARK: - The Review Sheet

/// Every project track with the title the photo proposes for it, editable, and a tick to use it;
/// the album and artist the same way. Nothing changes until **Use Titles**, which is one undo
/// step. A title the person typed is unticked to begin with, so it's replaced only if they tick it.
struct CasePhotoReviewSheet: View {
    @State private var draft: CasePhotoProposal
    @Environment(\.dismiss) private var dismiss
    let onApply: (CasePhotoProposal) -> Void

    init(proposal: CasePhotoProposal, onApply: @escaping (CasePhotoProposal) -> Void) {
        _draft = State(initialValue: proposal)
        self.onApply = onApply
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Track List from Photo").font(.headline)
            Text("\(draft.recognizedTrackCount) tracks were read from the photo. Tick the titles to use and correct any that were misread. Lengths within 2 seconds of the track's are marked with a check.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Toggle(isOn: $draft.includesAlbumTitle) { Text("Album") }
                        .toggleStyle(.checkbox)
                    TextField("Album Title", text: $draft.albumTitle)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Toggle(isOn: $draft.includesAlbumPerformer) { Text("Artist") }
                        .toggleStyle(.checkbox)
                    TextField("Album Artist", text: $draft.albumPerformer)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Divider()
            ScrollView {
                VStack(spacing: 6) {
                    ForEach($draft.rows) { $row in
                        reviewRow($row)
                    }
                }
            }

            HStack {
                Text("Edit › Undo puts the old titles back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Use Titles") {
                    onApply(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.rows.contains(where: \.isIncluded) && !draft.includesAlbumTitle && !draft.includesAlbumPerformer)
            }
        }
        .padding(18)
        .frame(minWidth: 600, idealWidth: 680, minHeight: 380, idealHeight: 520)
    }

    // MARK: - One Track

    private func reviewRow(_ row: Binding<CasePhotoProposal.Row>) -> some View {
        let value = row.wrappedValue
        return HStack(spacing: 8) {
            Toggle(isOn: row.isIncluded) { Text("Use") }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .accessibilityLabel(KroutonL10n.tr("Use this title"))
            Text(value.number, format: .number)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 22, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                TextField("Title", text: row.title)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 4) {
                    if value.currentIsTyped {
                        Image(systemName: "pencil")
                            .help("You typed this title. It's replaced only if you tick it")
                    }
                    Text(verbatim: value.currentTitle.isEmpty ? KroutonL10n.tr("No title yet") : value.currentTitle)
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if draft.showsPerformers {
                TextField("Artist", text: row.performer)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
            }
            lengthBadge(value)
                .frame(width: 70, alignment: .trailing)
        }
    }

    @ViewBuilder
    private func lengthBadge(_ row: CasePhotoProposal.Row) -> some View {
        if let seconds = row.recognizedSeconds {
            HStack(spacing: 3) {
                if row.lengthsAgree {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                Text(Duration.seconds(seconds), format: .time(pattern: .minuteSecond))
                    .monospacedDigit()
            }
            .font(.caption)
            .help(row.lengthsAgree ? Text("The photo's length matches this track") : Text("The photo's length differs from this track's"))
        }
    }
}
