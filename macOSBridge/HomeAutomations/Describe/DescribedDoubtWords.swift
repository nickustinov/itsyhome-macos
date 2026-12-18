//
//  DescribedDoubtWords.swift
//  macOSBridge
//
//  Says what isn't clear about a part of a sentence
//

import Foundation

extension HomeAutomationWords {

    func text(_ part: DescribedPart) -> String {
        let words = part.quote
        switch part.doubt {
        case .guess?:
            return String(localized: "describe.doubt.guess", defaultValue: "Is this what “\(words)” means?", bundle: .macOSBridge)
        case .ambiguous?:
            return String(localized: "describe.doubt.ambiguous", defaultValue: "Which one is meant by “\(words)”?", bundle: .macOSBridge)
        case .numberMissing?:
            return String(localized: "describe.doubt.number", defaultValue: "“\(words)” doesn't say how much. Please check the number.", bundle: .macOSBridge)
        case .timeMissing?:
            return String(localized: "describe.doubt.time", defaultValue: "“\(words)” – at what time?", bundle: .macOSBridge)
        case .relative?:
            return String(localized: "describe.doubt.relative", defaultValue: "“\(words)”: an automation can only set a fixed number. Please check it.", bundle: .macOSBridge)
        case .unsupported?:
            return String(localized: "describe.doubt.unsupported", defaultValue: "Not every device can do all of “\(words)”, so a part of it is left out.", bundle: .macOSBridge)
        case .missing?:
            return String(localized: "describe.doubt.missing", defaultValue: "Your home has no such device: “\(words)”", bundle: .macOSBridge)
        case .waiting?:
            return String(localized: "describe.doubt.waiting", defaultValue: "“\(words)”: Apple Home can't wait. A sensor rule on the Sensors page can notice when something stays the same for a while.", bundle: .macOSBridge)
        case .separate?:
            return String(localized: "describe.doubt.separate", defaultValue: "“\(words)” needs a second automation.", bundle: .macOSBridge)
        case .impossible(let topic)?:
            return Self.text(topic, words)
        case .notUnderstood?, nil:
            return String(localized: "describe.doubt.unclear", defaultValue: "“\(words)” isn't clear.", bundle: .macOSBridge)
        }
    }

    private static func text(_ topic: ImpossibleTopic, _ words: String) -> String {
        switch topic {
        case .interval:
            return String(localized: "describe.doubt.interval", defaultValue: "“\(words)”: automations repeat on days of the week, not more often. You can add several times instead.", bundle: .macOSBridge)
        case .weather:
            return String(localized: "describe.doubt.weather", defaultValue: "“\(words)”: Apple Home doesn't know the weather.", bundle: .macOSBridge)
        case .doorbell:
            return String(localized: "describe.doubt.doorbell", defaultValue: "“\(words)”: your home has no doorbell that can start an automation.", bundle: .macOSBridge)
        case .phone:
            return String(localized: "describe.doubt.phone", defaultValue: "“\(words)”: Apple Home doesn't know about calls. Calls on this Mac work with the microphone sensor, on the Sensors page.", bundle: .macOSBridge)
        case .sleep:
            return String(localized: "describe.doubt.sleep", defaultValue: "“\(words)”: Apple Home doesn't know who is asleep.", bundle: .macOSBridge)
        case .entertainment:
            return String(localized: "describe.doubt.entertainment", defaultValue: "“\(words)”: Itsyhome can't play or hear anything.", bundle: .macOSBridge)
        case .message:
            return String(localized: "describe.doubt.message", defaultValue: "“\(words)”: automations can't send messages.", bundle: .macOSBridge)
        case .shopping:
            return String(localized: "describe.doubt.shopping", defaultValue: "“\(words)”: that's not something a home can do.", bundle: .macOSBridge)
        }
    }

    /// What it would add: "Anyone arrives".
    func text(_ contents: [DescribedPart.Content]) -> String {
        contents.compactMap { content -> String? in
            switch content {
            case .trigger(let trigger): return text(trigger)
            case .condition(let condition): return text(condition)
            case .actions(let actions):
                let all = texts(actions)
                let separator = HomeAutomationWords.phraseSeparator
                guard all.count > 5 else { return all.joined(separator: separator) }
                let some = all.prefix(3).joined(separator: separator)
                return String(localized: "describe.answer.more", defaultValue: "\(some) and \(all.count - 3) more", bundle: .macOSBridge)
            case .days(let days, _): return Self.text(weekdays: days)
            case .turnOffAfter(let seconds): return Self.text(turnOffAfter: seconds)
            case .removal: return nil
            }
        }.joined(separator: HomeAutomationWords.phraseSeparator)
    }
}
