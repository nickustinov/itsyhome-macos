//
//  CameraViewController+Snapshots.swift
//  Itsyhome
//
//  Snapshot handling and timers
//

import UIKit
import HomeKit

extension CameraViewController {

    // MARK: - Snapshots

    func takeAllSnapshots() {
        if isHomeAssistant {
            takeAllHASnapshots()
            return
        }

        for accessory in cameraAccessories {
            // A live or negotiating tile needs no snapshot, and captures
            // compete with stream negotiation for the HomeKit daemon pipe.
            guard streamEngine.control(for: accessory.uniqueIdentifier) == nil,
                  let profile = accessory.cameraProfiles?.first,
                  let snapshotControl = profile.snapshotControl else { continue }

            snapshotControl.delegate = self
            snapshotControls[accessory.uniqueIdentifier] = snapshotControl
            snapshotControl.takeSnapshot()
        }
    }

    func startSnapshotTimer() {
        stopSnapshotTimer()
        // Snapshots only refresh visible tiles. backToGrid runs while the panel
        // hides (closing from the detail view), and restarting the timer there
        // kept every camera capturing with the panel closed (#177).
        guard panelVisible else { return }
        if isHomeAssistant {
            startHASnapshotTimer()
            return
        }
        snapshotTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(CameraSnapshotInterval.stored()), repeats: true) { [weak self] _ in
            self?.takeAllSnapshots()
        }
    }

    func stopSnapshotTimer() {
        snapshotTimer?.invalidate()
        snapshotTimer = nil
        haSnapshotTimer?.invalidate()
        haSnapshotTimer = nil
    }

    func startTimestampTimer() {
        stopTimestampTimer()
        timestampTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.updateTimestampLabels()
        }
    }

    func stopTimestampTimer() {
        timestampTimer?.invalidate()
        timestampTimer = nil
    }

    func updateTimestampLabels() {
        for cell in collectionView.visibleCells {
            guard let snapshotCell = cell as? CameraSnapshotCell,
                  let indexPath = collectionView.indexPath(for: cell),
                  indexPath.item < cameraCount else { continue }
            let uuid = cameraUUID(at: indexPath.item)
            if !isHomeAssistant, streamEngine.stream(for: uuid) != nil {
                snapshotCell.showLive()
            } else {
                snapshotCell.updateTimestamp(since: snapshotTimestamps[uuid])
            }
        }
    }
}
