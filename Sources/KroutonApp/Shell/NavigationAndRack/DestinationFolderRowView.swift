import Foundation
import SwiftUI

// MARK: - Destination Card's Folder Row

/// The folder a rip or label card saves into, with **Choose…** to pick another one. The folder
/// panel is the main window's one SwiftUI `.fileImporter` (`StageImporterBridge`).
struct DestinationFolderRowView: View {
    /// The folder as the card holds it; "~" stands for the home folder.
    let folderPath: String
    let onChoose: (URL) -> Void

    private var shownPath: String {
        ((folderPath as NSString).expandingTildeInPath as NSString).abbreviatingWithTildeInPath
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(verbatim: shownPath)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(Text(verbatim: shownPath))
            Spacer(minLength: 4)
            Button("Choose…") {
                StageImporterBridge.shared.presentImporter(allowedTypes: [.folder], allowsMultiple: false) { urls in
                    if let folder = urls.first { onChoose(folder) }
                }
            }
            .controlSize(.small)
            .help("Choose the folder this card saves into")
        }
    }
}
