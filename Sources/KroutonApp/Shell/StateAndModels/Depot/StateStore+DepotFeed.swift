import Foundation
import OpticalCore
import SwiftUI

// MARK: - StateStore — Depot Feed

@MainActor
extension StateStore {
    /// The last feed Krouton fetched, so the Depot opens with a list even when offline.
    nonisolated static var depotFeedCacheURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("app.krouton/depot-feed.json")
    }

    /// Shows the cached (or bundled) feed as soon as it is read (off the main actor), then
    /// fetches the current one.
    func loadDepotFeed() {
        let bundled = Bundle.main.url(forResource: "depot-snapshot", withExtension: "json")
            ?? Bundle.module.url(forResource: "depot-snapshot", withExtension: "json")
        let candidates = [Self.depotFeedCacheURL, bundled].compactMap { $0 }
        Task { @MainActor in
            let saved = await Task.detached(priority: .utility) { () -> DepotFeedRead? in
                for candidate in candidates {
                    if let data = try? Data(contentsOf: candidate), let feed = try? DepotFeed.decode(data) {
                        return DepotFeedRead(feed: feed)
                    }
                }
                return nil
            }.value
            if let saved { applyDepotFeed(saved) }
            await refreshDepotFeed()
        }
    }

    func refreshDepotFeed() async {
        guard let url = URL(string: self.customDepotFeedURL), url.scheme == "https" else {
            self.depotFeedStatus = "The feed address must start with https://."
            return
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                self.depotFeedStatus = "The depot didn't answer. Showing the list from \(self.depotFeedGenerated ?? "an earlier visit")."
                return
            }
            // Decoded, checked against the image cache and saved for next time, off the main actor.
            let cacheURL = Self.depotFeedCacheURL
            let read = try await Task.detached(priority: .utility) { () throws -> DepotFeedRead in
                let feed = try DepotFeed.decode(data)
                try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: cacheURL, options: .atomic)
                return DepotFeedRead(feed: feed)
            }.value
            applyDepotFeed(read)
            self.depotFeedStatus = nil
        } catch {
            self.depotFeedStatus = "Couldn't update the depot list: \(error.localizedDescription)"
        }
    }

    func applyDepotFeed(_ read: DepotFeedRead) {
        let feed = read.feed
        let enabled = Dictionary(self.depotChannels.map { ($0.id, $0.isEnabled) }, uniquingKeysWith: { first, _ in first })
        self.depotChannels = feed.channels.map { channel in
            DepotFeedSubscription(
                id: channel.id, name: channel.title, description: channel.about,
                itemCount: feed.items.filter { $0.channel == channel.id }.count,
                isEnabled: enabled[channel.id] ?? true, sfSymbol: (channel.symbol ?? "opticaldisc") + ".fill"
            )
        }
        let symbols = Dictionary(self.depotChannels.map { ($0.id, $0.sfSymbol) }, uniquingKeysWith: { first, _ in first })
        let searchResults = self.depotItems.filter { $0.feed == nil }
        self.depotItems = feed.items.map { item in
            item.catalogItem(channelSymbols: symbols, isDownloaded: read.downloadedItemIDs.contains(item.id))
        } + searchResults
        self.depotFeedGenerated = feed.generated.map { String($0.prefix(10)) }
    }

    // MARK: - Getting an Item

    func downloadAndStageDepotItem(id: String, jumpToInspector: Bool = false) {
        guard let item = self.depotItems.first(where: { $0.id == id }) else { return }
        guard let feedItem = item.feed else {
            downloadInternetArchiveResult(item, jumpToInspector: jumpToInspector)
            return
        }
        switch feedItem.kind {
        case "link":
            EnvironmentValues().openURL(feedItem.homepage)
            return
        case "files":
            if let url = feedItem.download?.url { EnvironmentValues().openURL(url) }
            return
        default:
            break
        }
        if self.depotDownloadProgress[id] != nil { return }
        self.depotDownloadProgress[id] = 0.01
        rejectedDropNotice = nil
        Task { @MainActor in
            do {
                let imageURL = try await Task.detached(priority: .userInitiated) {
                    try await DepotDownloader.fetchImage(for: feedItem) { fraction in
                        Task { @MainActor in
                            if self.depotDownloadProgress[id] != nil { self.depotDownloadProgress[id] = max(0.01, min(0.98, fraction)) }
                        }
                    }
                }.value
                self.depotDownloadProgress.removeValue(forKey: id)
                if let index = self.depotItems.firstIndex(where: { $0.id == id }) { self.depotItems[index].isDownloaded = true }
                await stageDepotImage(imageURL, for: item, jumpToInspector: jumpToInspector)
                NotificationPoster.shared.dispatchEvent(
                    id: "depot", title: KroutonL10n.tr("Depot Download Checked"),
                    subtitle: String(format: KroutonL10n.tr("%@ matched its SHA-256 and is on the deck."), item.title), store: self)
            } catch {
                self.depotDownloadProgress.removeValue(forKey: id)
                rejectedDropNotice = String(format: KroutonL10n.tr("Couldn't get %@: %@"), item.title, error.localizedDescription)
            }
        }
    }

    /// Puts a finished disc image on the deck and opens Burn Disc Image. The image is read off
    /// the main actor, after any files still being added.
    func stageImageForBurning(_ url: URL) {
        let previous = stagingTask
        stagingTask = Task { @MainActor [weak self] in
            if let previous { await previous.value }
            let entry = await StateStore.inspectedOffMain(url)
            guard let self else { return }
            // The image goes on the Burn Image deck, whichever format was open.
            self.activateContentKind(.single(.imageBurn))
            self.stagedFiles = [entry]
            self.leaveDiscOpenForMoreSessions = false
            self.selectedCategory = .burn
            self.selectedTaskID = "image-burn"
        }
    }

    func stageDepotImage(_ url: URL, for item: DepotCatalogItem, jumpToInspector: Bool) async {
        let entry = await Self.inspectedOffMain(url)
        // A Depot image always belongs to the Burn Image slot. Only switch screens or change the
        // disc title and session options when the user is still in the Depot and asked to jump, or
        // is already working on the Burn Image deck.
        self.stagedDepotItemID = item.id
        let shouldJump = jumpToInspector && selectedCategory == .depot
        let isOnImageDeck = selectedCategory == .burn && activeContentKind == .single(.imageBurn)
        if shouldJump || isOnImageDeck {
            activateContentKind(.single(.imageBurn))
            stagedFiles = [entry]
            applyDepotBurnMetadata(for: item)
            if shouldJump {
                selectedCategory = .burn
                selectedTaskID = "image-burn"
            }
        } else if activeContentKind == .single(.imageBurn) {
            stagedFiles = [entry]
        } else {
            otherKindFiles[.single(.imageBurn)] = [entry]
        }
    }

    /// Opens the staged Depot image in Burn Disc Image and applies its disc title and session option.
    func openStagedDepotImage() {
        selectedCategory = .burn
        selectedTaskID = "image-burn"
        if let id = self.stagedDepotItemID, let item = self.depotItems.first(where: { $0.id == id }) {
            applyDepotBurnMetadata(for: item)
        }
    }

    private func applyDepotBurnMetadata(for item: DepotCatalogItem) {
        self.leaveDiscOpenForMoreSessions = item.feed?.burn?.leaveOpen ?? false
        discVolumeTitle = String(item.id.uppercased().replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: ".", with: "_").prefix(32))
    }

    private func downloadInternetArchiveResult(_ item: DepotCatalogItem, jumpToInspector: Bool) {
        let folder = DepotDownloader.cacheDirectory
        let target = folder.appendingPathComponent(item.id + ".iso")
        if self.depotDownloadProgress[item.id] != nil { return }
        self.depotDownloadProgress[item.id] = 0.05
        Task { @MainActor in
            let cached = await Task.detached(priority: .userInitiated) { () -> Bool in
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                return FileManager.default.fileExists(atPath: target.path)
            }.value
            if cached {
                self.depotDownloadProgress.removeValue(forKey: item.id)
                await stageDepotImage(target, for: item, jumpToInspector: jumpToInspector)
                return
            }
            do {
                try await Self.materializeDepotImageToCache(item: item, destinationURL: target)
                self.depotDownloadProgress.removeValue(forKey: item.id)
                await stageDepotImage(target, for: item, jumpToInspector: jumpToInspector)
                rejectedDropNotice = "\(item.title) came from an Internet Archive search, so it has no checksum to confirm it against."
            } catch {
                self.depotDownloadProgress.removeValue(forKey: item.id)
                rejectedDropNotice = String(format: KroutonL10n.tr("Couldn't get %@: %@"), item.title, error.localizedDescription)
            }
        }
    }
}

// MARK: - A Feed as Read From Disk

/// A depot feed, and which of its items' images are already in the cache: read together off the
/// main actor, so showing the list doesn't check the disk once per item.
struct DepotFeedRead: Sendable {
    let feed: DepotFeed
    let downloadedItemIDs: Set<String>

    /// Reads the cache for `feed`. Checks the disk, so call it off the main actor.
    init(feed: DepotFeed) {
        self.feed = feed
        self.downloadedItemIDs = Set(feed.items.compactMap { item in
            DepotDownloader.imageURL(for: item).flatMap { FileManager.default.fileExists(atPath: $0.path) ? item.id : nil }
        })
    }
}
