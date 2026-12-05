import Foundation
import LabelKit
import OpticalCore
import SwiftUI

// MARK: - Auto-Label

/// Puts everything `AutoLabelComposer` makes on the label, as one step Undo takes back: the
/// title (tidied on this Mac when it's a raw volume or file name), the artwork framed clear of
/// the hole as the background, the colours taken from it, the track list and the rim line.
@MainActor
enum AutoLabelStoreAdapter {
    /// What Auto-Label set, for the line it shows afterwards.
    struct Applied: OptionSet, Sendable {
        let rawValue: Int
        static let title = Applied(rawValue: 1 << 0)
        static let artwork = Applied(rawValue: 1 << 1)
        static let colors = Applied(rawValue: 1 << 2)
        static let trackList = Applied(rawValue: 1 << 3)
        static let rim = Applied(rawValue: 1 << 4)
    }

    /// The text layers Auto-Label owns, so running it again replaces them instead of adding more.
    nonisolated static let titleLayerID = UUID(uuidString: "A0701ABE-0000-4000-8000-000000000001")!
    nonisolated static let rimLayerID = UUID(uuidString: "A0701ABE-0000-4000-8000-000000000002")!
    nonisolated static let trackListLayerID = UUID(uuidString: "A0701ABE-0000-4000-8000-000000000003")!

    @discardableResult
    static func generateAndApply(to store: StateStore) async -> String {
        let items = inputItems(store)
        var currentTitle = store.discVolumeTitle.isEmpty ? store.labelDiscTitle : store.discVolumeTitle
        var currentArtist = store.discPerformer.isEmpty ? store.labelSubtitle : store.discPerformer
        // A raw volume or file name ("SUMMER_2026_FINAL") becomes words with the on-device model.
        // A title the person typed on the label is theirs, and stays.
        var tidied = false
        let typedByPerson = store.discVolumeTitle.isEmpty && !store.labelDiscTitle.isEmpty
        if !typedByPerson, LabelSuggester.needsTidying(currentTitle),
           let suggestion = await LabelSuggester.suggest(volumeLabel: currentTitle, performer: currentArtist,
                                                                itemNames: items.map(\.title)) {
            if !suggestion.title.isEmpty { currentTitle = suggestion.title }
            if currentArtist.isEmpty { currentArtist = suggestion.subtitle }
            if store.autoLabelSearchQuery.isEmpty { store.autoLabelSearchQuery = suggestion.artworkQuery }
            tidied = true
        }

        // Harvesting, Vision framing and decoding all run off the main actor.
        let composed = await AutoLabelComposer.compose(albumTitle: currentTitle, albumPerformer: currentArtist, items: items)
        var artwork: LabelArtwork? = nil
        if let placement = composed.artwork { artwork = await LabelArtwork.decode(placement) }

        store.labelWorkspaceSubStore.recordUndoSnapshot(from: store)
        let applied = apply(composed, artwork: artwork, to: store)
        return summary(applied, titleTidied: tidied)
    }

    private static func inputItems(_ store: StateStore) -> [AutoLabelInputItem] {
        if !store.redBookTracks.isEmpty {
            return store.redBookTracks.map {
                AutoLabelInputItem(url: $0.url, title: $0.title, performer: $0.performer, durationSeconds: $0.durationSeconds)
            }
        }
        return store.stagedFiles.map { AutoLabelInputItem(url: $0.url, title: $0.name) }
    }

    // MARK: - Applying

    private static func apply(_ composed: AutoLabelComposition, artwork: LabelArtwork?, to store: StateStore) -> Applied {
        var applied: Applied = [.title]
        store.labelDiscTitle = composed.titleText
        if !composed.subtitleText.isEmpty { store.labelSubtitle = composed.subtitleText }
        if let artwork {
            store.labelArtwork = artwork
            store.labelBackgroundStyle = .coverArtwork
            applied.insert(.artwork)
        }
        if let palette = composed.palette {
            store.labelBgPrimaryColor = Color(red: palette.primary.r, green: palette.primary.g, blue: palette.primary.b)
            store.labelBgSecondaryColor = Color(red: palette.secondary.r, green: palette.secondary.g, blue: palette.secondary.b)
            applied.insert(.colors)
        }
        if !composed.tracklistLines.isEmpty { applied.insert(.trackList) }
        if !composed.rimBannerText.isEmpty { applied.insert(.rim) }
        store.labelTextElements = textLayers(for: composed, overArtwork: artwork != nil, replacing: store.labelTextElements)
        store.labelSelectedTextID = titleLayerID
        return applied
    }

    /// The label's text layers after Auto-Label: the person's own layers as they were, then the
    /// title on the top arc, the rim line along the bottom edge, and the track list to the right
    /// of the hole. Over artwork the text is white with a shadow, so it reads on any picture.
    nonisolated static func textLayers(for composed: AutoLabelComposition, overArtwork: Bool,
                                       replacing existing: [LabelTextElement]) -> [LabelTextElement] {
        let ownIDs: Set<UUID> = [titleLayerID, rimLayerID, trackListLayerID]
        var layers = existing.filter { !ownIDs.contains($0.id) }
        let ink = overArtwork ? RGBAColor(r: 1, g: 1, b: 1) : RGBAColor(r: 0.10, g: 0.11, b: 0.14)
        layers.append(LabelTextElement(id: titleLayerID, text: composed.titleText, isCurvedArc: true, radiusMM: 44,
                                       angleDegrees: 0, fontSizePoints: 16, isBold: true, color: ink))
        layers[layers.count - 1].hasDropShadow = overArtwork
        if !composed.rimBannerText.isEmpty {
            var rim = LabelTextElement(id: rimLayerID, text: composed.rimBannerText, isCurvedArc: true, radiusMM: 54,
                                       angleDegrees: 180, fontSizePoints: 9, letterTracking: 1.5,
                                       isBottomUpright: true, isBold: true, color: ink)
            rim.hasDropShadow = overArtwork
            layers.append(rim)
        }
        if !composed.tracklistLines.isEmpty {
            var list = LabelTextElement(id: trackListLayerID, text: composed.tracklistLines.joined(separator: "\n"),
                                        isCurvedArc: false, radiusMM: 32, angleDegrees: 90,
                                        fontSizePoints: composed.tracklistLines.count > 8 ? 5.5 : 7,
                                        letterTracking: 0, isBold: false, color: ink)
            list.hasDropShadow = overArtwork
            layers.append(list)
        }
        return layers
    }

    // MARK: - Saying What Was Set

    /// "Set the title, artwork, colors, track list and rim.", naming only what was set.
    nonisolated static func summary(_ applied: Applied, titleTidied: Bool = false) -> String {
        let parts: [(Applied, String)] = [
            (.title, KroutonL10n.tr("title")), (.artwork, KroutonL10n.tr("artwork")), (.colors, KroutonL10n.tr("colors")),
            (.trackList, KroutonL10n.tr("track list")), (.rim, KroutonL10n.tr("rim")),
        ]
        let names = parts.filter { applied.contains($0.0) }.map(\.1)
        let list = ListFormatter.localizedString(byJoining: names)
        let tidied = titleTidied ? KroutonL10n.tr("; title tidied on this Mac by Apple Intelligence") : ""
        return String(format: KroutonL10n.tr("Set the %@"), list) + tidied + "."
    }
}
