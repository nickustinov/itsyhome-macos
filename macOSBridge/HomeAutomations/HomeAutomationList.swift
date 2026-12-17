//
//  HomeAutomationList.swift
//  macOSBridge
//
//  The automations page's list: searching, filtering, and which ones won't run
//

import Foundation

/// Why an automation does nothing, though it's switched on.
enum HomeAutomationIssue: Equatable {
    case noHomeHub
    case outdatedHomeHub
    case noLocationAccess
    /// A device in it is no longer in the home.
    case missingDevice
    case noActions
    case noTriggers

    static func issue(of automation: HomeAutomation, words: HomeAutomationWords) -> HomeAutomationIssue? {
        if automation.triggers.isEmpty { return .noTriggers }
        if characteristics(of: automation).contains(where: words.isMissing) { return .missingDevice }
        if automation.actions.isEmpty && automation.keptActionCount == 0 { return .noActions }
        switch automation.problem {
        case .noHomeHub: return .noHomeHub
        case .outdatedHomeHub: return .outdatedHomeHub
        case .noLocationAccess: return .noLocationAccess
        case nil: return nil
        }
    }

    var text: String {
        switch self {
        case .noHomeHub: return String(localized: "home_automations.issue.no_hub", defaultValue: "Won't run – there's no home hub", bundle: .macOSBridge)
        case .outdatedHomeHub: return String(localized: "home_automations.issue.old_hub", defaultValue: "Won't run – the home hub needs an update", bundle: .macOSBridge)
        case .noLocationAccess: return String(localized: "home_automations.issue.no_location", defaultValue: "Won't run – Home can't use your location", bundle: .macOSBridge)
        case .missingDevice: return String(localized: "home_automations.issue.missing_device", defaultValue: "May not run – a device is no longer in your home", bundle: .macOSBridge)
        case .noActions: return String(localized: "home_automations.issue.no_actions", defaultValue: "Does nothing – it has no actions", bundle: .macOSBridge)
        case .noTriggers: return String(localized: "home_automations.issue.no_triggers", defaultValue: "Won't run – nothing starts it", bundle: .macOSBridge)
        }
    }

    /// Every characteristic the automation uses.
    static func characteristics(of automation: HomeAutomation) -> [String] {
        let triggers = automation.triggers.compactMap { trigger -> String? in
            if case .device(let id, _) = trigger { return id }
            return nil
        }
        let actions = automation.actions.compactMap { action -> String? in
            if case .set(let id, _) = action { return id }
            return nil
        }
        return triggers + actions + (automation.condition.map(characteristics) ?? [])
    }

    private static func characteristics(of condition: HomeAutomation.Condition) -> [String] {
        switch condition {
        case .all(let parts), .any(let parts): return parts.flatMap(characteristics)
        case .device(let id, _, _): return [id]
        default: return []
        }
    }
}

struct HomeAutomationList {

    enum Filter: CaseIterable {
        case all, on, off, issues, thisMac
    }

    struct Item {
        let automation: HomeAutomation
        let issue: HomeAutomationIssue?
        /// What starts it, and when only.
        let when: String
        let then: String
        /// Whether this Mac's microphone, camera or use is part of it.
        let usesThisMac: Bool
    }

    var query = ""
    var filter = Filter.all
    private(set) var items: [Item] = []

    init(data: HomeAutomationData = .init(), words: HomeAutomationWords? = nil) {
        let words = words ?? HomeAutomationWords(data: data)
        items = data.automations.map { automation in
            let when = ([words.triggers(automation)] + words.limits(automation)).joined(separator: " · ")
            return Item(
                automation: automation,
                issue: HomeAutomationIssue.issue(of: automation, words: words),
                when: when,
                then: words.actions(automation),
                usesThisMac: HomeAutomationList.usesThisMac(automation, words: words)
            )
        }.sorted {
            $0.automation.name.localizedStandardCompare($1.automation.name) == .orderedAscending
        }
        rooms = Dictionary(uniqueKeysWithValues: data.automations.map { automation in
            (automation.id, words.rooms(of: automation).joined(separator: " "))
        })
    }

    /// By automation, the rooms of its devices.
    private var rooms: [String: String] = [:]

    var shown: [Item] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return items.filter { item in
            passesFilter(item) && words.allSatisfy { word in
                [item.automation.name, item.when, item.then, rooms[item.automation.id] ?? ""].contains {
                    $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }
            }
        }
    }

    private func passesFilter(_ item: Item) -> Bool {
        switch filter {
        case .all: return true
        case .on: return item.automation.isEnabled
        case .off: return !item.automation.isEnabled
        case .issues: return item.issue != nil
        case .thisMac: return item.usesThisMac
        }
    }

    private static func usesThisMac(_ automation: HomeAutomation, words: HomeAutomationWords) -> Bool {
        words.devices(of: automation).contains { words.macSensor($0) != nil }
    }
}

extension HomeAutomationWords {

    func devices(of automation: HomeAutomation) -> [Device] {
        HomeAutomationIssue.characteristics(of: automation).compactMap { find($0)?.device }
    }

    func rooms(of automation: HomeAutomation) -> [String] {
        Array(Set(devices(of: automation).compactMap(\.room))).sorted()
    }
}
