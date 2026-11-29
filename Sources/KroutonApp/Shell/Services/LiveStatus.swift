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

    /// What `items` reads, as plain values, so the list can be worked out (and tested) without a
    /// `StateStore` or a `DriveController`.
    struct Inputs: Equatable, Sendable {
        struct Burn: Equatable, Sendable {
            var phase: String
            var detail: String
            var progress: Double
        }
        struct Rescue: Equatable, Sendable {
            var status: String
            var position: Int64
            var totalBytes: Int64
        }
        struct Build: Equatable, Sendable {
            var status: String
            var fraction: Double
        }
        var burn: Burn?
        var rescue: Rescue?
        var avchd: Build?
        /// Depot downloads in progress, by item id.
        var downloads: [String: Double] = [:]
        /// The titles of the Depot items being downloaded, by item id.
        var downloadTitles: [String: String] = [:]

        // The tests build inputs with this; the app reads the stores (below).
        // periphery:ignore
        init(burn: Burn? = nil, rescue: Rescue? = nil, avchd: Build? = nil,
             downloads: [String: Double] = [:], downloadTitles: [String: String] = [:]) {
            self.burn = burn
            self.rescue = rescue
            self.avchd = avchd
            self.downloads = downloads
            self.downloadTitles = downloadTitles
        }

        /// Reads the stores. Called from views and the widget, so the reads are tracked.
        @MainActor
        init(store: StateStore, driveController: DriveController) {
            if driveController.isExecutingQueue {
                burn = Burn(phase: driveController.activeJobPhase, detail: driveController.activeJobDetail,
                            progress: driveController.activeJobProgress)
            }
            if store.rescue.isRunning {
                let map = store.rescue.map
                rescue = Rescue(status: store.rescue.status, position: map?.currentPosition ?? 0, totalBytes: map?.totalBytes ?? 0)
            }
            if store.avchd.isRunning {
                avchd = Build(status: store.avchd.status, fraction: store.avchd.fraction)
            }
            downloads = store.depotDownloadProgress
            for item in store.depotItems where downloads[item.id] != nil && downloadTitles[item.id] == nil {
                downloadTitles[item.id] = item.title
            }
        }
    }

    /// Whether anything `items` would list is running, reading only the running flags.
    static func isAnythingRunning(store: StateStore, driveController: DriveController) -> Bool {
        driveController.isExecutingQueue || store.rescue.isRunning || store.avchd.isRunning || !store.depotDownloadProgress.isEmpty
    }

    static func items(store: StateStore, driveController: DriveController) -> [Item] {
        items(Inputs(store: store, driveController: driveController))
    }

    static func items(_ inputs: Inputs) -> [Item] {
        var items: [Item] = []
        if let burn = inputs.burn {
            let progress = min(1, max(0, burn.progress))
            items.append(Item(id: "burn", title: burn.phase.isEmpty ? KroutonL10n.tr("Burning") : burn.phase,
                              detail: burn.detail, fraction: progress > 0 ? progress : nil, symbol: "opticaldisc"))
        }
        if let rescue = inputs.rescue {
            let total = Double(rescue.totalBytes)
            items.append(Item(id: "rescue", title: KroutonL10n.tr("Rescuing a disc"), detail: rescue.status,
                              fraction: total > 0 ? Double(rescue.position) / total : nil, symbol: "bandage"))
        }
        if let avchd = inputs.avchd {
            items.append(Item(id: "avchd", title: KroutonL10n.tr("Making an AVCHD disc image"), detail: avchd.status,
                              fraction: avchd.fraction > 0 ? avchd.fraction : nil, symbol: "film"))
        }
        for (itemID, fraction) in inputs.downloads.sorted(by: { $0.key < $1.key }) {
            let name = inputs.downloadTitles[itemID] ?? itemID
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
