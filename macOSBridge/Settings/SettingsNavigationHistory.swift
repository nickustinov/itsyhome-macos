//
//  SettingsNavigationHistory.swift
//  macOSBridge
//
//  The trail behind the back and forward buttons of the settings window
//

struct SettingsNavigationHistory {

    private(set) var current: SettingsSection
    private var backTrail: [SettingsSection] = []
    private var forwardTrail: [SettingsSection] = []

    init(current: SettingsSection) {
        self.current = current
    }

    var canGoBack: Bool { !backTrail.isEmpty }
    var canGoForward: Bool { !forwardTrail.isEmpty }

    mutating func visit(_ section: SettingsSection) {
        guard section != current else { return }
        backTrail.append(current)
        forwardTrail = []
        current = section
    }

    mutating func goBack() {
        guard let previous = backTrail.popLast() else { return }
        forwardTrail.append(current)
        current = previous
    }

    mutating func goForward() {
        guard let next = forwardTrail.popLast() else { return }
        backTrail.append(current)
        current = next
    }
}
