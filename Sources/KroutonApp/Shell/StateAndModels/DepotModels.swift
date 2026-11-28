import Foundation

// MARK: - Depot Models

/// One disc image card in the Depot: from the depot.krouton.app feed or an Internet Archive search.
struct DepotCatalogItem: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var subtitle: String
    var channel: String
    var version: String
    var sizeDisplay: String
    var architecture: String
    var bootStandard: String
    var sha256Short: String
    var sfSymbol: String
    var isDownloaded: Bool
    /// The depot.krouton.app entry this card shows; nil for Internet Archive search results.
    var feed: DepotFeed.Item? = nil
}

/// A section of the depot feed that can be shown or hidden (Settings › Disc Image Depot).
struct DepotFeedSubscription: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var description: String
    var itemCount: Int
    var isEnabled: Bool
    var sfSymbol: String
}
