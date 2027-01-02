import DiskArbitration
import Foundation
import IOKit

// MARK: - Drive Hardware Watcher

/// Tells the drive controller when the drives or their discs may have changed, from the services that
/// already watch them, so it doesn't have to ask DiscRecording every 2 seconds:
///
/// - IOKit matching notifications for `IOSCSIPeripheralDeviceType05` (the driver of every
///   optical drive, USB or SATA): a drive plugged in or unplugged.
/// - IOKit general-interest messages from each of those drivers: the drive reports a media
///   state change (tray, insert, eject, blank or not) to its clients and to interested parties.
/// - DiskArbitration appeared, disappeared and description-changed callbacks: a disc's media
///   published or gone, and a volume mounted or unmounted.
///
/// Everything is delivered on the main queue and coalesced into one `onChange` call per burst
/// (DiskArbitration reports every existing disk when it starts). With nothing happening, the
/// watcher costs no wakeups at all.
@MainActor
final class DriveHardwareWatcher {
    /// The driver class every MMC (optical) drive gets.
    static let driverClass = "IOSCSIPeripheralDeviceType05"
    /// `kIOMessageServiceIsTerminated` (`iokit_common_msg(0x010)`); the macro isn't imported.
    static let serviceIsTerminatedMessage: natural_t = 0xE000_0010
    /// How long a burst of events is gathered before `onChange` runs.
    static let coalescingDelay: Duration = .milliseconds(250)

    private let onChange: @MainActor () -> Void
    private var notifyPort: IONotificationPortRef?
    fileprivate var firstMatchIterator: io_iterator_t = 0
    private var matchIterators: [io_iterator_t] = []
    private var interests: [UInt64: DriverInterest] = [:]
    private var diskSession: DASession?
    private var changePending = false

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    /// IOKit and DiskArbitration hold this object's address, and DiskArbitration keeps its session
    /// alive while a queue is set: without this, they would go on calling a freed watcher.
    isolated deinit {
        stop()
    }

    /// True while the watcher is registered with IOKit or DiskArbitration.
    var isRunning: Bool { notifyPort != nil || diskSession != nil }

    // MARK: - Starting and Stopping

    /// Registers with IOKit and DiskArbitration. Safe to call twice.
    func start() {
        guard !isRunning else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()

        if let port = IONotificationPortCreate(kIOMainPortDefault) {
            IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
            notifyPort = port
            for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                var iterator: io_iterator_t = 0
                let result = IOServiceAddMatchingNotification(
                    port, type, IOServiceMatching(Self.driverClass), driveDriversMatched, context, &iterator)
                guard result == KERN_SUCCESS else { continue }
                matchIterators.append(iterator)
                if type == kIOFirstMatchNotification { firstMatchIterator = iterator }
                // Taking the drives already attached arms the notification.
                drain(iterator, watchingNewDrivers: type == kIOFirstMatchNotification)
            }
        }

        if let session = DASessionCreate(kCFAllocatorDefault) {
            DARegisterDiskAppearedCallback(session, nil, opticalDiskAppearedOrDisappeared, context)
            DARegisterDiskDisappearedCallback(session, nil, opticalDiskAppearedOrDisappeared, context)
            DARegisterDiskDescriptionChangedCallback(session, nil, nil, opticalDiskDescriptionChanged, context)
            DASessionSetDispatchQueue(session, DispatchQueue.main)
            diskSession = session
        }
    }

    /// Unregisters everything. Pending changes are dropped.
    func stop() {
        if let session = diskSession {
            DASessionSetDispatchQueue(session, nil)
            diskSession = nil
        }
        for interest in interests.values { IOObjectRelease(interest.notification) }
        interests.removeAll()
        for iterator in matchIterators { IOObjectRelease(iterator) }
        matchIterators.removeAll()
        firstMatchIterator = 0
        if let port = notifyPort {
            IONotificationPortDestroy(port)
            notifyPort = nil
        }
    }

    // MARK: - Events

    /// Gathers a burst of events into one `onChange` call.
    func signal() {
        guard !changePending else { return }
        changePending = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.coalescingDelay)
            guard let self, self.changePending else { return }
            self.changePending = false
            self.onChange()
        }
    }

    /// Takes every service from a matching iterator; for newly matched drivers, also asks for
    /// their media messages.
    fileprivate func drain(_ iterator: io_iterator_t, watchingNewDrivers: Bool) {
        while case let service = IOIteratorNext(iterator), service != 0 {
            if watchingNewDrivers { watchMessages(from: service) }
            IOObjectRelease(service)
        }
    }

    private func watchMessages(from service: io_service_t) {
        guard let port = notifyPort else { return }
        var entryID: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service, &entryID) == KERN_SUCCESS, interests[entryID] == nil else { return }
        let interest = DriverInterest(watcher: self, entryID: entryID)
        var notification: io_object_t = 0
        let result = IOServiceAddInterestNotification(
            port, service, kIOGeneralInterest, driveDriverMessage,
            Unmanaged.passUnretained(interest).toOpaque(), &notification)
        guard result == KERN_SUCCESS else { return }
        interest.notification = notification
        interests[entryID] = interest
    }

    /// Drops the message subscription of a driver that has gone.
    fileprivate func driverTerminated(entryID: UInt64) {
        if let interest = interests.removeValue(forKey: entryID) { IOObjectRelease(interest.notification) }
    }

    /// The watcher behind a callback's context pointer, passed as its address: a raw pointer
    /// isn't `Sendable`, so the callbacks carry the number onto the main actor.
    fileprivate nonisolated static func watcher(at address: UInt) -> DriveHardwareWatcher? {
        guard let context = UnsafeMutableRawPointer(bitPattern: address) else { return nil }
        return Unmanaged<DriveHardwareWatcher>.fromOpaque(context).takeUnretainedValue()
    }
}

// MARK: - Driver Message Subscription

/// One driver's general-interest notification; its address is the notification's refcon. The
/// watcher's dictionary keeps it alive until the driver goes or the watcher stops.
@MainActor
private final class DriverInterest {
    weak var watcher: DriveHardwareWatcher?
    let entryID: UInt64
    var notification: io_object_t = 0

    init(watcher: DriveHardwareWatcher, entryID: UInt64) {
        self.watcher = watcher
        self.entryID = entryID
    }
}

// MARK: - C Callbacks

// IOKit and DiskArbitration call these on the main queue (`IONotificationPortSetDispatchQueue`,
// `DASessionSetDispatchQueue`), so each hops onto the main actor without waiting.

private func driveDriversMatched(_ context: UnsafeMutableRawPointer?, _ iterator: io_iterator_t) {
    let address = UInt(bitPattern: context)
    MainActor.assumeIsolated {
        guard let watcher = DriveHardwareWatcher.watcher(at: address) else { return }
        // One callback serves both registrations; only newly matched drivers get a message
        // subscription (a terminated one can't be subscribed to).
        watcher.drain(iterator, watchingNewDrivers: iterator == watcher.firstMatchIterator)
        watcher.signal()
    }
}

// periphery:ignore:parameters service,argument - IOKit's callback signature.
private func driveDriverMessage(
    _ refcon: UnsafeMutableRawPointer?, _ service: io_service_t, _ messageType: natural_t, _ argument: UnsafeMutableRawPointer?
) {
    let address = UInt(bitPattern: refcon)
    MainActor.assumeIsolated {
        guard let refcon = UnsafeMutableRawPointer(bitPattern: address) else { return }
        let interest = Unmanaged<DriverInterest>.fromOpaque(refcon).takeUnretainedValue()
        guard let watcher = interest.watcher else { return }
        if messageType == DriveHardwareWatcher.serviceIsTerminatedMessage {
            watcher.driverTerminated(entryID: interest.entryID)
        }
        watcher.signal()
    }
}

// periphery:ignore:parameters disk - DiskArbitration's callback signature.
private func opticalDiskAppearedOrDisappeared(_ disk: DADisk, _ context: UnsafeMutableRawPointer?) {
    let address = UInt(bitPattern: context)
    MainActor.assumeIsolated { DriveHardwareWatcher.watcher(at: address)?.signal() }
}

// periphery:ignore:parameters disk,keys - DiskArbitration's callback signature.
private func opticalDiskDescriptionChanged(_ disk: DADisk, _ keys: CFArray, _ context: UnsafeMutableRawPointer?) {
    let address = UInt(bitPattern: context)
    MainActor.assumeIsolated { DriveHardwareWatcher.watcher(at: address)?.signal() }
}
