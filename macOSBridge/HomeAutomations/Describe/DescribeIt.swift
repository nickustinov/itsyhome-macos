//
//  DescribeIt.swift
//  macOSBridge
//
//  Whether automations can be described in words on this Mac, and the
//  conversation about one
//

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum DescribeIt {

    enum Availability {
        case ready(DescriberModel)
        /// Apple Intelligence is off in System Settings.
        case turnedOff
        /// Its model is still being downloaded.
        case preparing
        /// This Mac, its macOS or its language can't do it.
        case unsupported
    }

    static var availability: Availability {
        #if canImport(FoundationModels)
        // macOS 26 has an older model, which reads sentences differently
        guard #available(macOS 27.0, *) else { return .unsupported }
        switch SystemLanguageModel.default.availability {
        case .available:
            let language = Locale(identifier: Locale.preferredLanguages.first ?? Locale.current.identifier)
            return AppleDescriberModel.supports(language) ? .ready(AppleDescriberModel()) : .unsupported
        case .unavailable(.appleIntelligenceNotEnabled): return .turnedOff
        case .unavailable(.modelNotReady): return .preparing
        case .unavailable: return .unsupported
        }
        #else
        return .unsupported
        #endif
    }

    /// Nil where the Mac can't listen.
    static func speechWriter() -> SpeechWriter? {
        if #available(macOS 26.0, *) { return Dictation() }
        return nil
    }

    /// Sentences that work in this home.
    static func examples(_ data: HomeAutomationData, _ words: HomeAutomationWords) -> [String] {
        func name(_ type: String, _ isIncluded: (HomeAutomationData.Device) -> Bool = { _ in true }) -> String? {
            data.devices.first { $0.type == type && isIncluded($0) }?.name
        }
        guard let light = name(ServiceTypes.lightbulb) else { return [] }
        var examples: [String] = []
        if let door = name(ServiceTypes.contactSensor) {
            examples.append(String(localized: "describe.example.door", defaultValue: "When \(door) opens after sunset, turn on \(light) for 5 minutes", bundle: .macOSBridge))
        } else {
            examples.append(String(localized: "describe.example.sunset", defaultValue: "Turn on \(light) half an hour before sunset, only if someone is home", bundle: .macOSBridge))
        }
        let color = name(ServiceTypes.lightbulb) { device in device.characteristics.contains { $0.type == CharacteristicTypes.hue && $0.isWritable } }
        if let color, data.devices.contains(where: { words.macSensor($0) == .microphone }) {
            examples.append(String(localized: "describe.example.microphone", defaultValue: "When my Mac's microphone is on, turn \(color) red", bundle: .macOSBridge))
        } else {
            examples.append(String(localized: "describe.example.night", defaultValue: "When everyone has left, turn off all lights", bundle: .macOSBridge))
        }
        return examples
    }
}

/// What was said about a draft, and what is still to be settled.
final class DescribeSession {

    private struct Step {
        let draft: HomeAutomationDraft
        let sentence: String
        let parts: [DescribedPart]
        let doubts: [DescribedPart]
    }

    private let model: DescriberModel
    /// The last sentence and what it became.
    private(set) var sentence = ""
    private(set) var parts: [DescribedPart] = []
    /// In the order they were said.
    private(set) var doubts: [DescribedPart] = []
    private var steps: [Step] = []

    init(model: DescriberModel) {
        self.model = model
    }

    var canUndo: Bool { !steps.isEmpty }

    /// - Returns: what is clear, for the draft.
    func say(_ sentence: String, about draft: HomeAutomationDraft) async throws -> [DescribedPart.Content] {
        let step = Step(draft: draft, sentence: self.sentence, parts: parts, doubts: doubts)
        // "the kitchen one" can be the answer to a question
        if let (doubt, choice) = answer(sentence) {
            steps.append(step)
            settle(doubt)
            return choice.contents
        }

        let describer = AutomationDescriber(data: draft.data, words: draft.words, model: model)
        let found = try await describer.describe(sentence, changing: draft.isEmpty ? nil : draft.edited)
        try Task.checkCancellation()
        steps.append(step)
        (self.sentence, parts) = (sentence, found)
        // "at 7:30" answers "at what time?"
        let hasTime = found.contains { if case .trigger(let trigger)? = $0.content { return $0.doubt == nil && trigger.isTime } else { return false } }
        doubts.removeAll { $0.isNote || hasTime && $0.doubt == .timeMissing }
        doubts += found.filter { $0.doubt != nil }
        return found.filter { $0.doubt == nil || $0.isNote }.compactMap(\.content)
    }

    /// - Returns: the draft as it was, and the sentence to say differently.
    func undo() -> (draft: HomeAutomationDraft, sentence: String)? {
        guard let step = steps.popLast() else { return nil }
        let undone = sentence
        (sentence, parts, doubts) = (step.sentence, step.parts, step.doubts)
        return (step.draft, undone)
    }

    /// - Parameter isLeftOut: its words became nothing.
    func settle(_ doubt: DescribedPart, isLeftOut: Bool = false) {
        if let index = doubts.firstIndex(of: doubt) { doubts.remove(at: index) }
        if isLeftOut { parts.removeAll { $0 == doubt } }
    }

    private func answer(_ sentence: String) -> (DescribedPart, DescribedPart.Choice)? {
        let said = WordSet(sentence)
        guard said.words.count < 5 else { return nil }
        // A time can be any other too
        for doubt in doubts where !doubt.choices.isEmpty && doubt.doubt != .timeMissing {
            // What the choices have in common says nothing
            let named = doubt.choices.filter { choice in
                WordSet(choice.label).words.contains { word in
                    said.contains(word) && !doubt.choices.allSatisfy { WordSet($0.label).contains(word) }
                }
            }
            if named.count == 1 { return (doubt, named[0]) }
        }
        return nil
    }
}

extension DescribedPart {
    /// It's in the draft already, and only has to be looked at.
    var isNote: Bool {
        guard content != nil else { return false }
        switch doubt {
        case .numberMissing?, .relative?, .unsupported?, .separate?: return true
        default: return false
        }
    }
}
