//
//  HomeAutomation.swift
//  Itsyhome
//
//  An automation that runs on the home hub, as plain data: HomeKit's own
//  objects exist only on the Catalyst side of the app
//

import Foundation

struct HomeAutomation: Codable, Equatable, Identifiable {

    // MARK: - Parts

    enum SunEvent: String, Codable {
        case sunrise, sunset
    }

    struct ClockTime: Codable, Equatable {
        var hour: Int
        var minute: Int
    }

    /// Someone coming or going, as a trigger.
    enum Movement: String, Codable, CaseIterable {
        case firstArrives, lastLeaves, anyoneArrives, anyoneLeaves, iArrive, iLeave
    }

    /// Someone being home or not, as a condition.
    enum Presence: String, Codable, CaseIterable {
        case someoneHome, nobodyHome, iAmHome, iAmAway
    }

    enum Change: Codable, Equatable {
        case any
        case becomes(Double)
        /// Rises above `min`, drops below `max`, or gets between the two.
        case within(min: Double?, max: Double?)
    }

    /// Any one of an automation's triggers starts it.
    enum Trigger: Codable, Equatable {
        case time(ClockTime)
        /// Minutes; negative is before.
        case sun(SunEvent, offset: Int)
        case people(Movement)
        case device(characteristic: String, Change)
        /// Made by another app and not understood here: its place among the
        /// trigger's events, so that saving puts it back as it was.
        case kept(Int)
    }

    /// A moment of the day, as the edge of a time window.
    enum Moment: Codable, Equatable {
        case clock(ClockTime)
        case sun(SunEvent, offset: Int)
    }

    enum Comparison: String, Codable, CaseIterable {
        case equal, notEqual, above, atLeast, below, atMost
    }

    indirect enum Condition: Codable, Equatable {
        case all([Condition])
        case any([Condition])
        case time(after: Moment?, before: Moment?)
        case people(Presence)
        case device(characteristic: String, Comparison, Double)
        /// Made by another app and not understood here: the way to it in the
        /// predicate's tree, so that saving puts it back as it was.
        case kept([Int])
    }

    enum Action: Codable, Equatable {
        case scene(String)
        case set(characteristic: String, value: Double)
    }

    /// Why the home hub doesn't run it, as HomeKit tells.
    enum Problem: String, Codable {
        case noHomeHub, outdatedHomeHub, noLocationAccess
    }

    // MARK: - The automation

    /// HomeKit's id; empty for one that isn't saved yet.
    var id = ""
    var name = ""
    var isEnabled = true
    var problem: Problem?

    var triggers: [Trigger] = []
    var condition: Condition?
    /// As in Calendar, 1 is Sunday. Empty for every day.
    var weekdays: [Int] = []
    var runsOnce = false

    var actions: [Action] = []
    /// Seconds after which HomeKit puts everything back as it was.
    var turnOffAfter: Int?

    /// Parts of another app's automation that can't be shown, and stay.
    var keptActionCount = 0
    var hasKeptRepeat = false
    var hasKeptEnd = false
    /// HomeKit's older kind, which has one time, one weekday at most and no
    /// conditions.
    var isTimer = false
}

// MARK: - The home

/// The home's automations, and everything they can be made of.
struct HomeAutomationData: Codable, Equatable {

    struct Scene: Codable, Equatable {
        let id: String
        let name: String
        /// What it sets, as far as it can be read.
        var actions: [HomeAutomation.Action] = []
    }

    /// A HomeKit service.
    struct Device: Codable, Equatable {
        let id: String
        let name: String
        let room: String?
        let type: String
        let characteristics: [Characteristic]
    }

    struct Characteristic: Codable, Equatable {
        let id: String
        let type: String
        /// HomeKit's description, for a kind Itsyhome has no words for.
        let name: String
        var value: Double?
        var min: Double?
        var max: Double?
        var step: Double?
        var unit: String?
        /// Whether a change of it can start an automation.
        var notifies = false
        var isWritable = false
    }

    /// Devices that go by one name in Itsyhome. An automation can only hold the
    /// devices themselves.
    struct Group: Codable, Equatable {
        let name: String
        let room: String?
        let devices: [String]
    }

    enum Hub: String, Codable {
        case connected, disconnected, missing
    }

    var automations: [HomeAutomation] = []
    var devices: [Device] = []
    var scenes: [Scene] = []
    /// Added by the Mac side, which keeps them.
    var groups: [Group] = []
    /// HomeKit lets only administrators change automations.
    var canEdit = false
    var hub = Hub.missing
}

/// An edit to save: `original` is nil for a new automation. Only what differs
/// between the two is written.
struct HomeAutomationChange: Codable, Equatable {
    var original: HomeAutomation?
    var edited: HomeAutomation
    /// The automation a new one is a copy of, for what can't be shown in it.
    var source: String?
    /// What to call the scene that holds its actions, which other apps list.
    var actionsName = ""
}

extension Notification.Name {
    /// The home's automations were changed, by this app or another.
    static let homeAutomationsDidChange = Notification.Name("com.itsyhome.homeAutomationsDidChange")
    /// A device's new state: "id" (String) of the characteristic and "value"
    /// (Double).
    static let homeCharacteristicDidChange = Notification.Name("com.itsyhome.homeCharacteristicDidChange")
}
