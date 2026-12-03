//
//  CameraGridPin.swift
//  Itsyhome
//
//  The camera grid pinned out of the menu bar
//

import Foundation

/// Whether the camera grid is pinned: popped out of the menu bar into a
/// window that stays open above other windows, can be dragged anywhere and
/// opens where it was left. The panel manager writes it when the camera
/// view's pin button asks; the camera view reads it to draw that button.
enum CameraGridPin {

    static let key = "cameraGridPinned"

    static func isPinned(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key)
    }

    static func setPinned(_ pinned: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(pinned, forKey: key)
    }

    /// `cameraPanelPointerDidChange` carries a Bool under this key.
    static let pointerInsideKey = "pointerInside"
}

extension Notification.Name {
    /// Posted by the panel manager when the pointer enters or leaves the
    /// camera panel, so the grid shows its pin button only then.
    static let cameraPanelPointerDidChange = Notification.Name("com.itsyhome.cameraPanelPointerDidChange")
}
