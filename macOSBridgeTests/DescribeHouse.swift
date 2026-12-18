//
//  DescribeHouse.swift
//  macOSBridgeTests
//
//  Reads the sentences of DescribeHouse.txt, which were written without
//  knowing the code, and tells how what became of them differs
//

import Foundation
@testable import macOSBridge

/// A line: the sentence, what should come of it and a note, with tabs between
/// them. Two ways to read it are separated by " || ".
/// - T: what starts it, C: only if, D: weekdays (1 is Sunday, x is once),
///   A: what to do, O: off after so many seconds
/// - ?: something to ask about
struct DescribeHouse {

    struct Result {
        /// Parts that are in the draft without having been asked for.
        let wrong: Set<String>
        let missing: Set<String>
        let asks: Bool
        let shouldAsk: Bool

        var isRight: Bool { wrong.isEmpty && missing.isEmpty && (asks || !shouldAsk) }
        /// Something is not as it was said, and nothing tells the user.
        var isSilent: Bool { !wrong.isEmpty || !asks && (shouldAsk || !missing.isEmpty) }
        /// Right, with a question that wasn't needed.
        var isOverAsked: Bool { isRight && asks && !shouldAsk }
    }

    let sentences: [(sentence: String, expected: [String])]

    init(_ text: String) {
        sentences = text.split(separator: "\n").compactMap { line in
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            return columns.count > 1 ? (columns[0], columns[1].components(separatedBy: " || ")) : nil
        }
    }

    static func compare(_ parts: [DescribedPart], with expected: [String]) -> Result {
        let (said, guessed, asks) = codes(parts)
        let results = expected.map { expected -> Result in
            let all = expected.split(separator: " ").map(String.init)
            let wanted = plain(Set(all.filter { $0 != "?" }.map { $0.hasPrefix("D:") && $0.hasSuffix("x") ? "D:x" : $0 }))
            return Result(wrong: said.subtracting(wanted), missing: wanted.subtracting(said).subtracting(guessed), asks: asks, shouldAsk: all.contains("?"))
        }
        func cost(_ result: Result) -> Int { (result.wrong.count + result.missing.count) * 2 + (result.isRight ? 0 : 1) }
        return results.min { cost($0) < cost($1) }!
    }

    // MARK: - In short

    static func codes(_ parts: [DescribedPart]) -> (said: Set<String>, guessed: Set<String>, asks: Bool) {
        func codes(_ contents: [DescribedPart.Content]) -> Set<String> { plain(Set(contents.flatMap(code))) }
        let said = parts.filter { $0.doubt == nil }, asked = parts.filter { $0.doubt != nil }
        return (codes(said.compactMap(\.content)), codes(asked.flatMap { [$0.content].compactMap { $0 } + $0.choices.flatMap(\.contents) }), !asked.isEmpty)
    }

    /// Without what goes without saying: a light at 40% is on, and a thermostat
    /// at 21° heats.
    private static func plain(_ codes: Set<String>) -> Set<String> {
        func device(_ code: String) -> Substring { code.prefix { $0 != "=" } }
        return codes.filter { code in
            guard code.hasPrefix("A:") else { return true }
            let others = codes.filter { $0 != code && device($0) == device(code) }
            if code.hasSuffix("=on") { return others.isEmpty }
            return !(code.hasSuffix("=heat") || code.hasSuffix("=cool") || code.hasSuffix("=auto")) || !others.contains { $0.hasSuffix("°") }
        }
    }

    private static func code(_ content: DescribedPart.Content) -> [String] {
        switch content {
        case .trigger(let trigger): return ["T:" + code(trigger)]
        case .condition(let condition): return (HomeAutomationDraft.parts(condition) ?? [condition]).map { "C:" + code($0) }
        case .days(let days, let once): return ["D:" + (once ? "x" : days.map(String.init).joined())].filter { $0 != "D:" }
        case .turnOffAfter(let seconds): return ["O:\(seconds)"]
        case .removal: return ["removal"]
        case .actions(let actions):
            return actions.compactMap { action in
                switch action {
                case .scene(let id): return "A:scene.\(id)"
                case .set(let id, let value): return id.hasSuffix(".sat") ? nil : "A:" + state(id, value)
                }
            }
        }
    }

    private static func code(_ trigger: HomeAutomation.Trigger) -> String {
        switch trigger {
        case .time(let time): return code(.clock(time))
        case .sun(let event, let offset): return code(HomeAutomation.Moment.sun(event, offset: offset))
        case .people(let movement): return movement.rawValue
        case .device(let id, .becomes(let value)): return state(id, value)
        case .device(let id, .within(let min, let max)): return device(id) + (min.map { ">\($0.formatted())" } ?? "") + (max.map { "<\($0.formatted())" } ?? "")
        case .device(let id, .any): return device(id)
        case .kept: return "kept"
        }
    }

    private static func code(_ moment: HomeAutomation.Moment) -> String {
        switch moment {
        case .clock(let time): return String(format: "%d:%02d", time.hour, time.minute)
        case .sun(let event, let offset): return event.rawValue + (offset == 0 ? "" : String(format: "%+d", offset))
        }
    }

    private static func code(_ condition: HomeAutomation.Condition) -> String {
        switch condition {
        case .all(let parts): return "(" + parts.map(code).joined(separator: "&") + ")"
        case .any(let parts): return "(" + parts.map(code).joined(separator: "|") + ")"
        case .time(let after, let before): return (after.map(code) ?? "") + ".." + (before.map(code) ?? "")
        case .people(let presence): return presence.rawValue
        case .device(let id, .equal, let value): return state(id, value)
        case .device(let id, .notEqual, let value): return state(id, value == 0 ? 1 : 0)
        case .device(let id, let comparison, let value): return device(id) + ([.above: ">", .below: "<", .atLeast: "≥", .atMost: "≤"][comparison] ?? "") + value.formatted()
        case .kept: return "kept"
        }
    }

    private static func device(_ id: String) -> String { String(id.prefix { $0 != "." }) }

    private static func state(_ id: String, _ value: Double) -> String {
        let device = device(id), number = value.formatted()
        func word(_ words: String...) -> String { words.indices.contains(Int(value)) ? words[Int(value)] : number }
        let state: String
        switch (device, id.dropFirst(device.count + 1)) {
        case (_, "on"): state = word("off", "on")
        case (_, "bri"), (_, "speed"): state = number + "%"
        case (_, "pos"): state = value == 0 ? "closed" : value == 100 ? "open" : number + "%"
        case (_, "hue"): state = NamedColor.allCases.first { $0.hueAndSaturation.hue == value }?.label.lowercased() ?? number
        case ("hall", "mode"): state = word("off", "heat", "cool", "auto")
        case (_, "mode"): state = word("auto", "heat", "cool")
        case ("hall", "tgt"), (_, "cool"), (_, "heat"): state = number + "°"
        case ("alarm", _): state = word("stay", "away", "night", "off", "triggered")
        case ("gar", _): state = word("open", "closed")
        case ("flock", _), ("block", _): state = word("unlocked", "locked")
        case ("fds", _), ("ws", _): state = word("closed", "open")
        case ("mot", _): state = word("nomotion", "motion")
        case ("leak", _): state = word("dry", "leak")
        case ("btn", _): state = word("single", "double", "long")
        default: state = number
        }
        return "\(device)=\(state)"
    }
}
