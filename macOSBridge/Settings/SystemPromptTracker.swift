//
//  SystemPromptTracker.swift
//  macOSBridge
//
//  Notices when a macOS permission question has covered Itsyhome
//

import Foundation

/// macOS asks for permissions, such as access to the local network, in a
/// process of its own. After the answer it returns to the app in front before
/// Itsyhome, because it skips menu bar apps, and the settings end up behind it.
struct SystemPromptTracker {

    static let promptBundleId = "com.apple.UserNotificationCenter"

    private enum Front {
        case other
        case itsyhome
        case promptOverItsyhome
    }

    private let ownBundleId: String?
    private var front = Front.other

    init(ownBundleId: String?) {
        self.ownBundleId = ownBundleId
    }

    /// - Returns: whether this app took the place that was Itsyhome's before
    ///   the question.
    mutating func appActivated(_ bundleId: String?) -> Bool {
        switch bundleId {
        case ownBundleId:
            front = .itsyhome
            return false
        case Self.promptBundleId:
            front = front == .itsyhome ? .promptOverItsyhome : .other
            return false
        default:
            defer { front = .other }
            return front == .promptOverItsyhome
        }
    }
}
