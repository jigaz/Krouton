import Foundation
import OpticalCore

// MARK: - Catalog Records

extension HFSImageWriter {
    /// Placeholder records with exact key and payload lengths (70/46/102 bytes) for counting
    /// catalog B-tree nodes before the allocation block size is chosen.
    static func catalogNodeEstimateRecords(_ items: [Item]) -> [HFSBTree.Record] {
        var records: [HFSBTree.Record] = []
        let dirPlaceholder = [UInt8](repeating: 0, count: 70)
        let threadPlaceholder = [UInt8](repeating: 0, count: 46)
        let filePlaceholder = [UInt8](repeating: 0, count: 102)
        for item in items {
            let parentID: UInt32 = item.cnid == 2 ? 1 : items[item.parent].cnid
            if item.isDir {
                records.append(.init(parent: parentID, name: item.name, data: dirPlaceholder))
                records.append(.init(parent: item.cnid, name: [], data: threadPlaceholder))
            } else {
                records.append(.init(parent: parentID, name: item.name, data: filePlaceholder))
            }
        }
        return records.sorted { HFSOrder.precedes(($0.parent, $0.name), ($1.parent, $1.name)) }
    }

    /// Every catalog record, in catalog order: for each folder its record (under its parent)
    /// and its thread (under itself, with an empty name); for each file its record.
    static func catalogRecords(_ items: [Item], stamp: UInt32, blockSize: UInt64) throws -> [HFSBTree.Record] {
        var records: [HFSBTree.Record] = []
        for item in items {
            let parentID: UInt32 = item.cnid == 2 ? 1 : items[item.parent].cnid
            if item.isDir {
                records.append(.init(parent: parentID, name: item.name, data: directoryRecord(item, stamp: stamp)))
                records.append(.init(parent: item.cnid, name: [], data: threadRecord(type: 3, parent: parentID, name: item.name)))
            } else {
                records.append(.init(parent: parentID, name: item.name, data: try fileRecord(item, blockSize: blockSize)))
            }
        }
        return records.sorted { HFSOrder.precedes(($0.parent, $0.name), ($1.parent, $1.name)) }
    }

    /// cdrDirRec, 70 bytes.
    static func directoryRecord(_ item: Item, stamp: UInt32) -> [UInt8] {
        var d = [UInt8](repeating: 0, count: 70)
        d[0] = 1
        d.replaceSubrange(4..<6, with: ByteOrder.be16(UInt16(min(item.children.count, 65_535))))
        d.replaceSubrange(6..<10, with: ByteOrder.be32(item.cnid))
        let created = item.cnid == 2 ? stamp : item.modified
        d.replaceSubrange(10..<14, with: ByteOrder.be32(created))
        d.replaceSubrange(14..<18, with: ByteOrder.be32(item.modified))
        // DInfo (16) and DXInfo (16) from the folder's Finder info.
        d.replaceSubrange(22..<54, with: item.finderInfo)
        return d
    }

    /// cdrFilRec, 102 bytes: one extent per fork, as the forks are contiguous.
    static func fileRecord(_ item: Item, blockSize: UInt64) throws -> [UInt8] {
        guard blockSize > 0 else { throw HFSError.tooLarge }
        let dataPhysical = roundUp(item.dataLength, blockSize)
        let resourceLength = UInt64(item.resource.count)
        let resourcePhysical = roundUp(resourceLength, blockSize)
        guard let dataStart16 = UInt16(exactly: item.dataStart),
              let dataLen32 = UInt32(exactly: item.dataLength),
              let dataPhys32 = UInt32(exactly: dataPhysical),
              let resourceStart16 = UInt16(exactly: item.resourceStart),
              let resourceLen32 = UInt32(exactly: resourceLength),
              let resourcePhys32 = UInt32(exactly: resourcePhysical),
              let dataBlocks16 = UInt16(exactly: dataPhysical / blockSize),
              let resourceBlocks16 = UInt16(exactly: resourcePhysical / blockSize) else {
            throw HFSError.tooLarge
        }
        var d = [UInt8](repeating: 0, count: 102)
        d[0] = 2
        d[2] = 0x80 // record in use
        d.replaceSubrange(4..<20, with: item.finderInfo[0..<16])
        d.replaceSubrange(20..<24, with: ByteOrder.be32(item.cnid))
        d.replaceSubrange(24..<26, with: ByteOrder.be16(dataStart16))
        d.replaceSubrange(26..<30, with: ByteOrder.be32(dataLen32))
        d.replaceSubrange(30..<34, with: ByteOrder.be32(dataPhys32))
        d.replaceSubrange(34..<36, with: ByteOrder.be16(resourceStart16))
        d.replaceSubrange(36..<40, with: ByteOrder.be32(resourceLen32))
        d.replaceSubrange(40..<44, with: ByteOrder.be32(resourcePhys32))
        d.replaceSubrange(44..<48, with: ByteOrder.be32(item.modified))
        d.replaceSubrange(48..<52, with: ByteOrder.be32(item.modified))
        d.replaceSubrange(56..<72, with: item.finderInfo[16..<32])
        if dataPhysical > 0 {
            d.replaceSubrange(74..<76, with: ByteOrder.be16(dataStart16))
            d.replaceSubrange(76..<78, with: ByteOrder.be16(dataBlocks16))
        }
        if resourcePhysical > 0 {
            d.replaceSubrange(86..<88, with: ByteOrder.be16(resourceStart16))
            d.replaceSubrange(88..<90, with: ByteOrder.be16(resourceBlocks16))
        }
        return d
    }

    /// cdrThdRec, 46 bytes.
    static func threadRecord(type: UInt8, parent: UInt32, name: [UInt8]) -> [UInt8] {
        var d = [UInt8](repeating: 0, count: 46)
        d[0] = type
        d.replaceSubrange(10..<14, with: ByteOrder.be32(parent))
        d[14] = UInt8(name.count)
        d.replaceSubrange(15..<15 + name.count, with: name)
        return d
    }

    // MARK: - Volume Header and Partition Map

    static func masterDirectoryBlock(_ items: [Item], stamp: UInt32, blockSize: UInt64, totalBlocks: UInt16,
                                     freeBlocks: UInt16, firstBlockSector: UInt16,
                                     extentsBlocks: UInt16, catalogBlocks: UInt16) -> [UInt8] {
        var m = [UInt8](repeating: 0, count: 512)
        func put(_ at: Int, _ bytes: [UInt8]) { m.replaceSubrange(at..<at + bytes.count, with: bytes) }
        let root = items[0]
        let rootFiles = root.children.filter { !items[$0].isDir }.count
        put(0, ByteOrder.be16(0x4244))
        put(2, ByteOrder.be32(stamp)); put(6, ByteOrder.be32(stamp))
        put(10, ByteOrder.be16(0x8100))            // written cleanly, locked (a CD is read-only)
        put(12, ByteOrder.be16(UInt16(rootFiles)))
        put(14, ByteOrder.be16(3))                 // volume bitmap from sector 3
        put(16, ByteOrder.be16(totalBlocks - freeBlocks))
        put(18, ByteOrder.be16(totalBlocks))
        put(20, ByteOrder.be32(UInt32(blockSize)))
        put(24, ByteOrder.be32(UInt32(blockSize * 4)))
        put(28, ByteOrder.be16(firstBlockSector))
        put(30, ByteOrder.be32(firstCNID + UInt32(items.count - 1)))
        put(34, ByteOrder.be16(freeBlocks))
        put(36, [UInt8(root.name.count)] + root.name)
        put(74, ByteOrder.be32(UInt32(extentsBlocks) * UInt32(blockSize)))
        put(78, ByteOrder.be32(UInt32(catalogBlocks) * UInt32(blockSize)))
        put(82, ByteOrder.be16(UInt16(root.children.count - rootFiles)))
        put(84, ByteOrder.be32(UInt32(items.filter { !$0.isDir }.count)))
        put(88, ByteOrder.be32(UInt32(items.filter(\.isDir).count - 1)))
        put(130, ByteOrder.be32(UInt32(extentsBlocks) * UInt32(blockSize)))
        put(134, ByteOrder.be16(0) + ByteOrder.be16(extentsBlocks))
        put(146, ByteOrder.be32(UInt32(catalogBlocks) * UInt32(blockSize)))
        put(150, ByteOrder.be16(extentsBlocks) + ByteOrder.be16(catalogBlocks))
        return m
    }

    /// Block 0: the driver descriptor ("ER"), 512-byte blocks, no drivers.
    static func driverDescriptor(totalBlocks: UInt32) -> [UInt8] {
        var d = [UInt8](repeating: 0, count: 512)
        d.replaceSubrange(0..<2, with: ByteOrder.be16(0x4552))
        d.replaceSubrange(2..<4, with: ByteOrder.be16(512))
        d.replaceSubrange(4..<8, with: ByteOrder.be32(totalBlocks))
        return d
    }

    /// One partition map entry ("PM").
    static func mapEntry(count: UInt32, start: UInt32, length: UInt32, name: String, type: String, status: UInt32) -> [UInt8] {
        var d = [UInt8](repeating: 0, count: 512)
        func put(_ at: Int, _ bytes: [UInt8]) { d.replaceSubrange(at..<at + bytes.count, with: bytes) }
        put(0, ByteOrder.be16(0x504D))
        put(4, ByteOrder.be32(count))
        put(8, ByteOrder.be32(start))
        put(12, ByteOrder.be32(length))
        put(16, Array(name.utf8.prefix(31)))
        put(48, Array(type.utf8.prefix(31)))
        put(80, ByteOrder.be32(0))
        put(84, ByteOrder.be32(length))
        put(88, ByteOrder.be32(status))
        return d
    }
}
