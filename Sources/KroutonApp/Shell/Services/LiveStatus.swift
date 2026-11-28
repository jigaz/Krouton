import DriveKit
import Foundation

// MARK: - What Krouton Is Doing Right Now

/// The work in progress that the menu bar shows: a burn, a rescue, an AVCHD build, Depot downloads.
/// Read from the stores, so the menu bar follows them with no timers of its own.
@MainActor
enum LiveStatus {
    /// When the progress item is in the menu bar (Settings › Notifications).
    enum MenuBarMode: String, CaseIterable, Identifiable, Sendable {
        case whileWorking = "While Krouton is working"
        case always = "Always"
        case never = "Never"
        var id: String { rawValue }

        /// What Settings › Notifications shows; the raw values are saved.
        var title: String {
            switch self {
            case .whileWorking: return KroutonL10n.tr("While Krouton is working")
            case .always: return KroutonL10n.tr("Always")
            case .never: return KroutonL10n.tr("Never")
            }
        }
    }

    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let detail: String
        /// 0…1, or nil when the length isn't known yet.
        let fraction: Double?
        let symbol: String
    }

    /// Whether anything `items` would list is running, reading only the running flags.
    static func isAnythingRunning(store: StateStore, driveController: DriveController) -> Bool {
        driveController.isExecutingQueue || store.rescue.isRunning || store.avchd.isRunning || !store.depotDownloadProgress.isEmpty
    }

    static func items(store: StateStore, driveController: DriveController) -> [Item] {
        var items: [Item] = []
        if driveController.isExecutingQueue {
            let progress = min(1, max(0, driveController.activeJobProgress))
            items.append(Item(id: "burn", title: driveController.activeJobPhase.isEmpty ? KroutonL10n.tr("Burning") : driveController.activeJobPhase,
                              detail: driveController.activeJobDetail, fraction: progress > 0 ? progress : nil, symbol: "opticaldisc"))
        }
        if store.rescue.isRunning {
            let map = store.rescue.map
            let total = Double(map?.totalBytes ?? 0)
            items.append(Item(id: "rescue", title: KroutonL10n.tr("Rescuing a disc"), detail: store.rescue.status,
                              fraction: total > 0 ? Double(map?.currentPosition ?? 0) / total : nil, symbol: "bandage"))
        }
        if store.avchd.isRunning {
            items.append(Item(id: "avchd", title: KroutonL10n.tr("Making an AVCHD disc image"), detail: store.avchd.status,
                              fraction: store.avchd.fraction > 0 ? store.avchd.fraction : nil, symbol: "film"))
        }
        for (itemID, fraction) in store.depotDownloadProgress.sorted(by: { $0.key < $1.key }) {
            let name = store.depotItems.first { $0.id == itemID }?.title ?? itemID
            items.append(Item(id: "depot-" + itemID, title: String(format: KroutonL10n.tr("Downloading %@"), name),
                              detail: KroutonL10n.tr("Disc Image Depot"), fraction: fraction, symbol: "arrow.down.circle"))
        }
        return items
    }

    /// The menu bar label: the furthest-behind task's percentage, so it reads as time left.
    static func labelText(_ items: [Item]) -> String {
        guard !items.isEmpty else { return "" }
        let known = items.compactMap(\.fraction)
        guard let slowest = known.min() else { return items.count > 1 ? "\(items.count)" : "" }
        return "\(Int((slowest * 100).rounded()))%"
    }
}
