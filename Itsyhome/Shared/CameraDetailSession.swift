//
//  CameraDetailSession.swift
//  Itsyhome
//

import Foundation

/// One visit to a HomeKit camera. The grid can reuse the same stream when
/// returning to the camera, so stream identity alone can't guard audio requests.
struct CameraDetailSession: Equatable {
    let cameraId: UUID
    private let visit = UUID()

    /// A doorbell or motion popup closes directly, with no grid to return to.
    func streamsToKeep(grid: [UUID], liveGrid: Bool, autoOpened: Bool) -> Set<UUID> {
        guard liveGrid, !autoOpened else { return [cameraId] }
        return Set(grid).union([cameraId])
    }
}
