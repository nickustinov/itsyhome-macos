//
//  SleepReadGate.swift
//  Itsyhome
//
//  Holds back accessory reads while the Mac sleeps
//

import Foundation

/// A sleeping Mac wakes for a few seconds at a time ("dark wake"), and on each
/// one HomeKit drops its accessories and brings them back. Re-reading them then
/// made the replies wake the Mac again, hundreds of times an hour (#187).
/// `systemDidWake` returns the accessories whose read was held.
struct SleepReadGate {

    private var isAsleep = false
    private var heldAccessoryIds: Set<UUID> = []

    mutating func systemWillSleep() {
        isAsleep = true
    }

    mutating func systemDidWake() -> Set<UUID> {
        isAsleep = false
        defer { heldAccessoryIds = [] }
        return heldAccessoryIds
    }

    mutating func allowsRead(of accessoryId: UUID) -> Bool {
        if isAsleep {
            heldAccessoryIds.insert(accessoryId)
        }
        return !isAsleep
    }
}
