//
//  DescribedPart.swift
//  macOSBridge
//
//  What a sentence says about an automation, part by part
//

import Foundation

/// A part of an automation and the words it came from.
struct DescribedPart: Equatable {

    enum Content: Equatable {
        case trigger(HomeAutomation.Trigger)
        case condition(HomeAutomation.Condition)
        case actions([HomeAutomation.Action])
        case days([Int], once: Bool)
        case turnOffAfter(Int)
        case removal(Removal)
    }

    /// What to take out of an automation: "without the kitchen light".
    struct Removal: Equatable {
        /// Of the devices that were named.
        var characteristics: [String] = []
        var scenes: [String] = []
        var conditions = false
        /// Times of day as conditions, and as triggers.
        var times = false
        var people = false
        var days = false
        var turnOffAfter = false

        var isEmpty: Bool { self == Removal() }
    }

    /// One of several devices it can be about, or all of them.
    struct Choice: Equatable {
        let label: String
        let contents: [Content]
    }

    /// Where it belongs, also when it has no content.
    enum Section {
        case triggers, conditions, actions
    }

    /// Why the user should look at it. Without a content there is nothing to
    /// put into the automation.
    enum Doubt: Equatable {
        /// Nothing in the words names what was chosen.
        case guess
        /// Several devices have the name: there are choices instead of a
        /// content.
        case ambiguous
        case numberMissing
        /// "every morning": there are times to choose from.
        case timeMissing
        /// "20% less": an automation doesn't know how it is now.
        case relative
        /// A device has no colour, or can't be dimmed.
        case unsupported
        case impossible(ImpossibleTopic)
        /// This home has no such device, for example no smoke sensor.
        case missing
        /// HomeKit can't wait until something has been so for a while, nor
        /// before it does something.
        case waiting
        /// It undoes another part, so it has to be an automation of its own.
        case separate
        case notUnderstood
    }

    let words: String
    var places: [SentenceText.Place]
    var section: Section
    var content: Content?
    var doubt: Doubt?
    var choices: [Choice] = []

    var start: Int { places.map(\.lowerBound).min() ?? 0 }

    /// Its words without an "and" at either end.
    var quote: String {
        let text = SentenceText(words)
        var place = text.all
        for and in text.matches(HomeLexicon.and).map(\.place) {
            if and.lowerBound == 0 { place = and.upperBound..<place.upperBound }
            if and.upperBound == text.all.upperBound, and.lowerBound > place.lowerBound { place = place.lowerBound..<and.lowerBound }
        }
        return text.text(place).trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - The same thing as a start and as a limit

extension HomeAutomation.Movement {
    /// How it is once it has happened.
    var after: HomeAutomation.Presence? {
        switch self {
        case .firstArrives, .anyoneArrives: return .someoneHome
        case .lastLeaves: return .nobodyHome
        case .iArrive: return .iAmHome
        case .iLeave: return .iAmAway
        case .anyoneLeaves: return nil
        }
    }
}

extension HomeAutomation.Presence {
    /// What has to happen for it to become so.
    var start: HomeAutomation.Movement {
        switch self {
        case .someoneHome: return .firstArrives
        case .nobodyHome: return .lastLeaves
        case .iAmHome: return .iArrive
        case .iAmAway: return .iLeave
        }
    }

    var opposite: HomeAutomation.Presence {
        switch self {
        case .someoneHome: return .nobodyHome
        case .nobodyHome: return .someoneHome
        case .iAmHome: return .iAmAway
        case .iAmAway: return .iAmHome
        }
    }
}

extension HomeAutomation.Moment {
    var trigger: HomeAutomation.Trigger {
        switch self {
        case .clock(let time): return .time(time)
        case .sun(let event, let offset): return .sun(event, offset: offset)
        }
    }
}

extension HomeAutomation.Comparison {
    var opposite: HomeAutomation.Comparison {
        switch self {
        case .equal: return .notEqual
        case .notEqual: return .equal
        case .above: return .atMost
        case .atMost: return .above
        case .below: return .atLeast
        case .atLeast: return .below
        }
    }
}

extension HomeAutomation.Condition {
    /// "unless …"
    var opposite: HomeAutomation.Condition {
        switch self {
        case .all(let parts): return .any(parts.map(\.opposite))
        case .any(let parts): return .all(parts.map(\.opposite))
        case .time(let after, let before): return .time(after: before, before: after)
        case .people(let presence): return .people(presence.opposite)
        case .device(let characteristic, let comparison, let value): return .device(characteristic: characteristic, comparison.opposite, value)
        case .kept: return self
        }
    }
}
