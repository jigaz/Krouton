import AudioKit
import Foundation
import OpticalCore

// MARK: - The Images a Disc Image File Card Writes

/// One image of the set a Disc Image File card saves: which disc of the plan it is, its volume
/// label, and where it goes.
struct DiscImageJob: Equatable, Sendable {
    /// Which disc of the plan, from 1.
    let number: Int
    /// How many discs the plan has.
    let total: Int
    /// The disc's volume label, as a burner would give it.
    let volumeLabel: String
    /// Where the image goes, as the card shows it ("~" for the home folder): the .cue of a
    /// .cue/.bin pair, or the .iso, .dmg or .cdr.
    let path: String

    /// `path` with "~" expanded.
    var url: URL { URL(fileURLWithPath: NSString(string: path).expandingTildeInPath) }
}

/// How a Disc Image File card turns the deck's disc plan into images: one image per planned
/// disc, each built as a burner builds that disc. A deck that fits one disc keeps the card's
/// file name; a set adds "_Disc_1", "_Disc_2"… to it. Pure, so it can be tested.
enum DiscImageSet {
    /// The file name of disc `disc` of `total`: "Album.cue" for one disc, "Album_Disc_2.cue"
    /// in a set.
    static func fileName(stem: String, ext: String, disc: Int, of total: Int) -> String {
        let base = total > 1 ? "\(stem)_Disc_\(disc)" : stem
        return ext.isEmpty ? base : "\(base).\(ext)"
    }

    /// The images a card at `cardPath` writes for a plan whose discs have these volume labels,
    /// in disc order. No labels counts as one disc.
    static func jobs(cardPath: String, volumeLabels: [String]) -> [DiscImageJob] {
        let path = cardPath as NSString
        let folder = path.deletingLastPathComponent
        let ext = path.pathExtension
        let stem = (path.lastPathComponent as NSString).deletingPathExtension
        let labels = volumeLabels.isEmpty ? [""] : volumeLabels
        let total = labels.count
        return labels.enumerated().map { offset, label in
            let name = fileName(stem: stem, ext: ext, disc: offset + 1, of: total)
            return DiscImageJob(number: offset + 1, total: total, volumeLabel: label,
                                path: folder.isEmpty ? name : (folder as NSString).appendingPathComponent(name))
        }
    }

    /// Why a card at `cardPath` can't save its images, or nil when it can: the path, or one disc's
    /// image path, is a folder or has no file name (`OutputFileReplacement.refusal`). Shown on
    /// the card as the path is typed, and checked again before any work.
    static func pathRefusal(cardPath: String, volumeLabels: [String], defaultExtension: String) -> String? {
        if let refusal = OutputFileReplacement.refusal(forOutputPath: cardPath, defaultExtension: defaultExtension) {
            return refusal
        }
        for job in jobs(cardPath: cardPath, volumeLabels: volumeLabels) {
            if let refusal = OutputFileReplacement.refusal(forOutputPath: job.path, defaultExtension: defaultExtension) {
                return refusal
            }
        }
        return nil
    }

    // MARK: - Names That Are Free

    /// How a disc's image is written, which decides the names its files can get.
    enum Writer: Equatable, Sendable {
        /// A .cue and the .bin beside it, whatever extension was typed.
        case audio
        /// A finished image from one of Krouton's writers, saved as an .iso or a .cdr.
        case finishedImage
        /// hdiutil, which writes the name it is given or adds .cdr or .dmg to it.
        case diskImageTool
    }

    /// Every file an image at `path` may be written as.
    static func possibleFiles(ofImageAt path: String, writer: Writer) -> [String] {
        let stem = (path as NSString).deletingPathExtension
        // An extension typed in capitals is kept, which is another file on a case-sensitive volume.
        func typed(_ extensions: String...) -> [String] {
            extensions.contains((path as NSString).pathExtension.lowercased()) ? [path] : []
        }
        switch writer {
        case .audio: return typed("cue") + [stem + ".cue", stem + ".bin"]
        case .finishedImage: return typed("iso", "cdr") + [stem + ".iso", stem + ".cdr"]
        case .diskImageTool: return [path, path + ".cdr", path + ".dmg"]
        }
    }

    /// `jobs(cardPath:volumeLabels:)` under a name that replaces nothing: the card's, or the
    /// card's with a number ("Backup 2.iso") when any file of any disc is already there. A set
    /// keeps one number for all its discs.
    static func jobsReplacingNothing(cardPath: String, volumeLabels: [String], writer: Writer,
                                     isTaken: (String) -> Bool = { FreeFileName.isTaken($0) }) -> [DiscImageJob] {
        let path = FreeFileName.first(for: cardPath) { candidate in
            jobs(cardPath: candidate, volumeLabels: volumeLabels)
                .contains { possibleFiles(ofImageAt: $0.path, writer: writer).contains(where: isTaken) }
        }
        return jobs(cardPath: path, volumeLabels: volumeLabels)
    }

    /// Whether `files`, as written, got another name than `job` has: its name was taken while the
    /// image was being built.
    static func wasRenamed(_ files: [URL], job: DiscImageJob, writer: Writer) -> Bool {
        let expected = possibleFiles(ofImageAt: job.url.lastPathComponent, writer: writer)
        return !files.allSatisfy { expected.contains($0.lastPathComponent) }
    }

    /// A card's path moved to `folder`, keeping its file name: `defaultName` when it has none,
    /// as when the path is a folder.
    static func cardPath(_ cardPath: String, movedTo folder: URL, defaultName: String) -> String {
        let hasName = OutputFileReplacement.refusal(forOutputPath: cardPath, defaultExtension: "iso") == nil
        let name = hasName ? (cardPath.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).lastPathComponent : defaultName
        return folder.appendingPathComponent(name).path
    }

    /// The files an image at `path` consists of: a .cue and the .bin beside it, or the one file.
    static func files(ofImageAt path: String) -> [String] {
        let ns = path as NSString
        guard ns.pathExtension.lowercased() == "cue" else { return [path] }
        return [path, ns.deletingPathExtension + ".bin"]
    }

    // MARK: - Volume Labels

    /// Each disc's volume label in an Audio CD plan: the disc's own label when it has one, else
    /// the deck's title with the disc number when there are several discs.
    static func audioVolumeLabels(plan: AudioDiscPlan, baseTitle: String) -> [String] {
        let total = max(1, plan.discs.count)
        return (1...total).map { number in
            DiscVolumeMetadata.resolvedVolumeLabel(
                baseTitle: baseTitle,
                customTitle: plan.discs.first(where: { $0.number == number })?.metadata.volumeLabel,
                discNumber: number,
                totalDiscs: total,
                fallback: "AUDIO_CD"
            )
        }
    }

    /// Each disc's volume label in a data plan of `discCount` discs, with the labels typed for
    /// single discs.
    static func dataVolumeLabels(discCount: Int, baseTitle: String, overrides: [Int: String],
                                 fallback: String) -> [String] {
        let total = max(1, discCount)
        return (1...total).map { number in
            DiscVolumeMetadata.resolvedVolumeLabel(
                baseTitle: baseTitle,
                customTitle: overrides[number],
                discNumber: number,
                totalDiscs: total,
                fallback: fallback
            )
        }
    }

    // MARK: - Sets That Can't Be Saved

    /// Why a deck of `discCount` discs in this format can't be saved as a set of images, or nil
    /// when it can (or is one disc). A CD-Extra keeps its data session on one disc, and a
    /// Blu-ray video keeps its one BDMV folder on one disc.
    static func setRefusal(formatID: FormatID?, burnSupport: BurnSupport?, discCount: Int) -> String? {
        guard discCount > 1 else { return nil }
        if formatID == .cdExtra {
            return "A CD-Extra keeps its data on one disc, so it must fit one CD. This one needs \(discCount). Remove tracks or data, then save the image again. Nothing was written."
        }
        if burnSupport == .bluRayVideo {
            return "A Blu-ray video keeps its BDMV folder on one disc, so it must fit one disc. This one needs \(discCount). Choose a larger disc, then save the image again. Nothing was written."
        }
        return nil
    }
}
