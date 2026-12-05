#if canImport(XCTest)
import XCTest
#endif
import BurnKit
import Foundation
import OpticalCore

/// A burner card as the pool sees it, without the app.
struct Card: BurnPoolCard, Equatable {
    let id = UUID()
    var isPooledBurner = true
    var targetDriveID: String
    var assignedPoolTicket: PoolBurnTicket?
    var isPoolTicketClaimed = false
    var pendingApprovalTicket: PoolBurnTicket?
    var spannedDiscNumber: Int?
    var completedCopies = 0
}

func tickets(discs: Int, copies: Int) -> [PoolBurnTicket] {
    DrivePoolState.buildTickets(spannedVolumeLabels: (1...discs).map { "DISC_\($0)" },
                                       perDiscBytes: [700_000_000], totalCopies: copies)
}
