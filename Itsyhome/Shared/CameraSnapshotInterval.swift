//
//  CameraSnapshotInterval.swift
//  Itsyhome
//
//  How often camera tiles that aren't live refresh, in seconds
//

import Foundation

/// Set in Settings → Cameras and read by the camera panel, which share the
/// process and its defaults but not their code.
enum CameraSnapshotInterval {

    static let key = "cameraSnapshotInterval"
    static let options = [5, 10, 30, 60]
    private static let standard = 30

    static func stored(in defaults: UserDefaults = .standard) -> Int {
        let value = defaults.integer(forKey: key)
        return options.contains(value) ? value : standard
    }
}
