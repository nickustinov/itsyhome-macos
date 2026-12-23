//
//  CameraStep.swift
//  Itsyhome
//
//  Going from one open camera to the next with the arrow keys
//

import Foundation

/// One arrow key press while a camera is open. The panel manager sees the
/// key and posts `cameraPanelStep`; the camera view opens the camera.
enum CameraStep: Int {
    case previous = -1
    case next = 1

    /// `cameraPanelStep` carries the raw value under this key.
    static let userInfoKey = "step"

    /// Key codes of the left and right arrow keys.
    init?(keyCode: UInt16) {
        switch keyCode {
        case 123: self = .previous
        case 124: self = .next
        default: return nil
        }
    }

    /// The camera to open, in grid order and around the ends. A camera that
    /// isn't in the grid (a hidden doorbell) leads to the first or last one.
    /// Nil when there is no other camera to go to.
    func target(from current: UUID, in cameras: [UUID]) -> UUID? {
        guard let index = cameras.firstIndex(of: current) else {
            return self == .next ? cameras.first : cameras.last
        }
        guard cameras.count > 1 else { return nil }
        return cameras[(index + rawValue + cameras.count) % cameras.count]
    }
}

extension Notification.Name {
    /// Posted by the panel manager when an arrow key is pressed while a
    /// camera is open.
    static let cameraPanelStep = Notification.Name("com.itsyhome.cameraPanelStep")
}
