import Foundation
import SwiftUI

// MARK: - Disc Image Card's Set

/// Under a Disc Image File card's path, when the deck needs several discs: how many images the
/// card writes (one per disc, named after the card's file with "_Disc_1", "_Disc_2"…), and in
/// Expert Mode each disc's file and volume label.
struct DiscImageSetSummaryView: View {
    /// The images the card writes, in disc order.
    let jobs: [DiscImageJob]
    let showsExpertDetail: Bool
    let accent: Color
    @State private var showsEachDisc = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(verbatim: String(format: KroutonL10n.tr("%lld disc images"), Int64(jobs.count)))
                    .font(.system(size: 11, weight: .semibold))
            } icon: {
                Image(systemName: "square.stack.3d.up.fill").foregroundStyle(accent)
            }
            .help(KroutonL10n.tr("The deck needs several discs. Running this card saves one image for each, in disc order."))
            if showsExpertDetail {
                DisclosureGroup(isExpanded: $showsEachDisc) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(jobs, id: \.number) { job in
                            discRow(job)
                        }
                    }
                    .padding(.top, 2)
                } label: {
                    Text("Each Disc's Image").font(.system(size: 10.5, weight: .medium))
                }
                .font(.system(size: 10.5))
            }
        }
    }

    private func discRow(_ job: DiscImageJob) -> some View {
        let shown = ((job.path as NSString).expandingTildeInPath as NSString).abbreviatingWithTildeInPath
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: String(format: KroutonL10n.tr("Disc %lld"), Int64(job.number)))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(accent)
                .fixedSize()
            Text(verbatim: shown)
                .font(.system(size: 10, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(Text(verbatim: "\(shown) • \(job.volumeLabel)"))
        }
    }
}
