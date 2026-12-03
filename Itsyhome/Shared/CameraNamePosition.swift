//
//  CameraNamePosition.swift
//  Itsyhome
//
//  Where the camera panel's tiles show each camera's name
//

import Foundation

/// Set in Settings → Cameras and read by the camera panel, which share the
/// process and its defaults but not their code. Lets the name move off a
/// timestamp or label the camera draws into its own picture.
enum CameraNamePosition: String, CaseIterable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case hidden

    static let key = "cameraNamePosition"

    static func stored(in defaults: UserDefaults = .standard) -> CameraNamePosition {
        defaults.string(forKey: key).flatMap(CameraNamePosition.init(rawValue:)) ?? .topLeft
    }

    var showsName: Bool {
        self != .hidden
    }
}
